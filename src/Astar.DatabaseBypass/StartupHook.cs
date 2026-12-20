using Astar.DatabaseBypass.Patches;

internal sealed class StartupHook
{
    public static void Initialize()
    {
        try
        {
            DatabaseVerificationBypassPatch.EnableOnce();
        }
        catch (Exception exception)
        {
            Console.Error.WriteLine("[Astar.DatabaseBypass] Failed to install the startup hook patch.");
            Console.Error.WriteLine(exception);
            throw;
        }
    }
}
