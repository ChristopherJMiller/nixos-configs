// Headless driver for Refresher's "Patch LBP1/2/3 for RPCS3" pipeline, so the
// patch runs non-interactively (e.g. inside a Nix build) against a dev_hdd0
// tree. Refresher's own CLI only does the legacy URL swap on a decrypted ELF,
// without the Patchwork plugin that Beacon requires.
//
// Usage: refresher-headless DEV_HDD0 TITLE_ID SERVER_URL [JOIN_KEY]
//
// Writes the patched game/<TITLE_ID>/USRDIR/EBOOT.BIN (original kept as
// EBOOT.BIN.ORIG), plugins/patchwork.sprx and plugins/patchwork/*.txt.

using NotEnoughLogs.Sinks;
using Refresher.Core;
using Refresher.Core.Patching.Pipelines;
using Refresher.Core.Patching.Pipelines.Lbp;
using Refresher.Core.Platform;
using GlobalState = Refresher.Core.State;

if (args.Length is < 3 or > 4)
{
    Console.Error.WriteLine("usage: refresher-headless DEV_HDD0 TITLE_ID SERVER_URL [JOIN_KEY]");
    return 2;
}

GlobalState.InitializeLogger([new ConsoleSink()]);

LbpRPCS3PatchPipeline pipeline = new();
pipeline.Initialize(new HeadlessPlatform());
pipeline.Inputs["hdd0-path"] = Path.GetFullPath(args[0]);
pipeline.Inputs["title-id"] = args[1];
pipeline.Inputs["url"] = args[2];
// Empty leaves the join key unset, which Patchwork randomizes.
pipeline.Inputs["lobby-password"] = args.Length > 3 ? args[3] : "";

await pipeline.ExecuteAsync();
return pipeline.State == PipelineState.Finished ? 0 : 1;

internal class HeadlessPlatform : LoggingPlatformInterface
{
    // The only question in this pipeline is whether to open the server's
    // registration page afterwards (or to use a stray patchwork.sprx found
    // next to the binary); both are "no" here.
    public override QuestionResult Ask(string question)
    {
        GlobalState.Logger.LogInfo(LogType.Platform, $"Answering no: {question}");
        return QuestionResult.No;
    }
}
