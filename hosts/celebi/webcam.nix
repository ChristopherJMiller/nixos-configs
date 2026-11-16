# Framework webcam module (2nd gen): image defaults, plus an on-demand
# "Framework Cam (Enhanced)" virtual camera with grain reduction and colour
# correction. Apps that pick the enhanced camera get the processed feed; the
# real camera only runs while one of them has it open (./webcam-enhance.py).
{ config, pkgs, ... }:

let
  loopbackNr = 10;

  webcam-enhance = pkgs.writers.writePython3Bin "webcam-enhance" {
    libraries = [ pkgs.python3Packages.inotify-simple ];
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./webcam-enhance.py);
in
{
  # Factory saturation (64) gives pink skin tones and sharpness 3 makes
  # low-light grain crunchy; community-reported fix. Dynamic framerate lets
  # auto exposure drop to ~9 fps in dim light, which looks choppy and adds
  # ~110 ms per frame; held at 30 fps, the extra grain is left to hqdn3d in
  # the enhanced camera below. Applied whenever the capture node appears
  # (boot, replug); uvcvideo restores control values itself across suspend.
  # The loopback device is tagged for systemd so the feeder service can wait
  # for dev-video10.device instead of crash-looping when the module isn't
  # loaded (e.g. right after it's added, before a reboot).
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="video4linux", ATTRS{idVendor}=="32ac", ATTRS{idProduct}=="001c", ATTR{index}=="0", RUN+="${pkgs.v4l-utils}/bin/v4l2-ctl -d $devnode -c saturation=50,sharpness=2,exposure_dynamic_framerate=0"
    SUBSYSTEM=="video4linux", KERNEL=="video${toString loopbackNr}", TAG+="systemd"
  '';

  # exclusive_caps=1: Chromium-based apps (Slack, Discord, Chrome) only list
  # a loopback device that advertises capture alone.
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
  boot.kernelModules = [ "v4l2loopback" ];
  boot.extraModprobeConfig = ''
    options v4l2loopback devices=1 video_nr=${toString loopbackNr} card_label="Framework Cam (Enhanced)" exclusive_caps=1
  '';

  home-manager.users.chris.systemd.user.services.webcam-enhance = {
    Unit = {
      Description = "On-demand enhanced webcam (v4l2loopback)";
      BindsTo = [ "dev-video${toString loopbackNr}.device" ];
      After = [
        "dev-video${toString loopbackNr}.device"
        "graphical-session.target"
      ];
      PartOf = [ "graphical-session.target" ];
    };
    # Started at login, or whenever the loopback device shows up later.
    Install.WantedBy = [
      "graphical-session.target"
      "dev-video${toString loopbackNr}.device"
    ];
    Service = {
      ExecStart = "${webcam-enhance}/bin/webcam-enhance";
      Environment = [
        "WEBCAM_LOOPBACK=/dev/video${toString loopbackNr}"
        "WEBCAM_CAMERA=/dev/v4l/by-id/usb-Framework_Laptop_Webcam_Module__2nd_Gen__FRANJBCHA14413006G-video-index0"
        "WEBCAM_FFMPEG=${pkgs.ffmpeg}/bin/ffmpeg"
        "WEBCAM_WIDTH=1280"
        "WEBCAM_HEIGHT=720"
        # Runs after the 1080p -> 720p downscale. hqdn3d: spatial + temporal
        # grain reduction from past frames only; eq: lift midtones a touch for
        # low light; lutyuv: pull Cr (red) down slightly against pink skin.
        # Under a third of one core on top of the MJPEG decode the app would
        # otherwise do itself, ~43 ms capture-to-output. Avoid look-ahead
        # filters like atadenoise: in dim light the camera drops to ~9 fps and
        # waiting for future frames measured ~345 ms, enough to break lip sync.
        # To tune by eye, put a chain in ~/.config/webcam-enhance/filters; it's
        # re-read every time the camera starts.
        "WEBCAM_FILTERS=hqdn3d=3:2:6:4,eq=gamma=1.05,lutyuv=v=val-2"
      ];
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
