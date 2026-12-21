# Printing: Canon PIXMA TS300 over USB, plugged in only some of the time.
#
# Driver: Canon's own cnijfilter2. Gutenprint stops at the TS31xx. That PPD only
# knows Letter, A4, 4x6, 3.5x5 and Postcard: no envelopes, no custom sizes.
#
# Driverless: the TS300 does speak IPP-over-USB. Interfaces 1 and 2 are vendor
# class at alt setting 0 but 7/1/4 at alt setting 1 (`lsusb -v -d 04a9:1829`;
# `lsusb -t` only shows the active alt setting, so it looks absent). ipp-usb
# picks the 7/1/4 alt settings and serves the printer's own IPP endpoint on
# ipp://localhost:60000/ipp/print, the same driverless path AirPrint uses.
# CUPS's usb backend only uses the 7/1/2 interface, so both can be used.
#
# So there are two queues for the one printer:
# - Canon_TS300: Canon's driver. Everyday Letter printing, and the `ts300`
#   maintenance commands, which need Canon's filters.
# - Canon_TS300_IPP: driverless, through ipp-usb. It offers the sizes the
#   printer itself reports, including custom ones from 3.5x5 to 8.5x26.6 in,
#   which is what envelopes need. lettergen prints A7 envelopes on it.
#   Its PPD (canon-ts300-ipp.ppd) was generated once from the printer, so the
#   queue exists whether or not the printer is connected. model = "everywhere"
#   would ask the printer at activation instead, and fail while it's unplugged.
#
# The queue is declarative and always present, plugged in or not. Its URI
# leaves out the serial number, so CUPS's usb backend matches any "Canon TS300
# series" (backend/usb-libusb.c print_cb). If a job is sent while the printer is
# unplugged, the backend waits for it ("Waiting for printer to become
# available") and prints once it's connected. Unplugging mid-job fails the
# backend. The retry-job policy below makes CUPS requeue that job, which then
# waits again. The default policy, stop-printer, would pause the queue until
# someone resumes it by hand.
#
# Day-to-day use is Plasma's print manager, already installed with Plasma:
# the tray applet and System Settings > Printers cover the queue, cancelling
# and pausing, and the Maintenance menu has Clean Print Heads and Print
# Self-Test Page (Canon's nozzle check). `ts300` below does the same from a
# shell, plus head alignment, which has no GUI button.
{ pkgs, ... }:

let
  queue = "Canon_TS300";

  # The driverless queue's PPD, installed where CUPS looks for models.
  ippPpd = pkgs.runCommand "canon-ts300-ipp-ppd" { } ''
    install -Dm644 ${./canon-ts300-ipp.ppd} $out/share/cups/model/canon-ts300-ipp.ppd
  '';

  # Canon ships its maintenance jobs as CUPS command files; its cmdtocanonij3
  # filter turns them into printer commands. CUPS picks the type up from the
  # "#CUPS-COMMAND" header, so a plain `lp` sends them.
  ts300 = pkgs.writeShellApplication {
    name = "ts300";
    runtimeInputs = [ pkgs.cups ];
    text = ''
      utl=${pkgs.cnijfilter2}/share/cmdtocanonij3
      queue=${queue}

      usage() {
        cat <<EOF
      Usage: ts300 <command>

        status   queue state and pending jobs
        check    print a nozzle check pattern (gaps/streaks = clogged nozzles)
        clean    clean the print heads (uses ink; run check afterwards)
        align    print head alignment
        test     print the CUPS test page
        cancel   cancel every job waiting on the printer
      EOF
      }

      case "''${1:-}" in
        status)
          lpstat -p "$queue" -o "$queue"
          ;;
        check) lp -d "$queue" -t "Nozzle check" "$utl/nozzlecheck.utl" ;;
        clean) lp -d "$queue" -t "Head cleaning" "$utl/cleaning.utl" ;;
        align) lp -d "$queue" -t "Head alignment" "$utl/autoalign.utl" ;;
        test) lp -d "$queue" -t "Test page" ${pkgs.cups}/share/cups/data/testprint ;;
        cancel) cancel -a "$queue" ;;
        -h | --help | help) usage ;;
        *)
          usage >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  services.printing = {
    enable = true;
    drivers = [
      pkgs.cnijfilter2
      ippPpd
    ];
    # cups-browsed (on by default with Avahi) adds a queue for every printer it
    # sees advertised, including the one ipp-usb advertises on localhost. That
    # made a third, automatic "Canon_TS300_series_USB" queue duplicating
    # Canon_TS300_IPP. The only printer here is this USB one, and cups-browsed
    # has had serious remote bugs (CVE-2024-47176).
    browsed.enable = false;
  };

  # Driverless IPP over USB (see the top of this file). Started by udev when the
  # printer is plugged in.
  services.ipp-usb.enable = true;

  hardware.printers = {
    ensurePrinters = [
      {
        name = queue;
        description = "Canon PIXMA TS300";
        location = "USB";
        deviceUri = "usb://Canon/TS300%20series";
        model = "canonts300.ppd";
        # lpadmin -o takes both PPD defaults and queue attributes.
        ppdOptions = {
          # The PPD defaults to A4.
          PageSize = "Letter";
          PageRegion = "Letter";
          printer-error-policy = "retry-job";
        };
      }
      {
        name = "Canon_TS300_IPP";
        description = "Canon PIXMA TS300 (driverless: envelopes, custom sizes)";
        location = "USB (ipp-usb)";
        deviceUri = "ipp://localhost:60000/ipp/print";
        model = "canon-ts300-ipp.ppd";
        ppdOptions = {
          PageSize = "Letter";
          # While unplugged, ipp-usb isn't running and the connection is
          # refused; retry-job keeps the job until the printer is back.
          printer-error-policy = "retry-job";
        };
      }
    ];
    ensureDefaultPrinter = queue;
  };

  environment.systemPackages = [ ts300 ];
}
