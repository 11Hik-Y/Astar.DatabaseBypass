using System.Reflection;
using System.Threading;
using Astar.DatabaseBypass.Diagnostics;
using HarmonyLib;
using SPTarkov.Server.Helpers;

namespace Astar.DatabaseBypass.Patches;

internal static class DatabaseVerificationBypassPatch
{
    private const string HarmonyId = "com.astar.spt.databasebypass.database-import";
    private static readonly object SyncRoot = new();
    private static readonly HashSet<Assembly> PatchedServerAssemblies = new();
    private static readonly Harmony HarmonyInstance = new(HarmonyId);
    private static int _enableRequested;

    internal static void EnableOnce()
    {
        if (Interlocked.Exchange(ref _enableRequested, 1) == 0)
        {
            AppDomain.CurrentDomain.AssemblyLoad += OnAssemblyLoad;
        }

        PatchServerAssembly(typeof(DatabaseImporter).Assembly, throwIfUnsupported: true);

        foreach (var loadedAssembly in AppDomain.CurrentDomain.GetAssemblies())
        {
            if (IsSptServerAssembly(loadedAssembly))
            {
                PatchServerAssembly(loadedAssembly, throwIfUnsupported: false);
            }
        }
    }

    private static void OnAssemblyLoad(object? sender, AssemblyLoadEventArgs args)
    {
        if (IsSptServerAssembly(args.LoadedAssembly))
        {
            PatchServerAssembly(args.LoadedAssembly, throwIfUnsupported: false);
        }
    }

    private static bool IsSptServerAssembly(Assembly assembly)
    {
        return string.Equals(assembly.GetName().Name, "SPT.Server", StringComparison.OrdinalIgnoreCase);
    }

    private static void PatchServerAssembly(Assembly serverAssembly, bool throwIfUnsupported)
    {
        lock (SyncRoot)
        {
            if (!PatchedServerAssemblies.Add(serverAssembly))
            {
                return;
            }

            var importerType = serverAssembly.GetType("SPTarkov.Server.Helpers.DatabaseImporter", throwOnError: false);
            if (importerType is null)
            {
                if (throwIfUnsupported)
                {
                    throw new MissingMemberException("SPTarkov.Server.Helpers.DatabaseImporter", "VerifyShippedFiles");
                }

                return;
            }

            var verifyShippedFiles = importerType.GetMethod(
                "VerifyShippedFiles",
                BindingFlags.Instance | BindingFlags.Public,
                binder: null,
                types: Type.EmptyTypes,
                modifiers: null
            );

            if (verifyShippedFiles is not null)
            {
                if (!HasOwnPrefix(verifyShippedFiles))
                {
                    var prefix = typeof(DatabaseVerificationBypassPatch).GetMethod(
                        nameof(SkipVerifyShippedFilesPrefix),
                        BindingFlags.Static | BindingFlags.NonPublic
                    )!;

                    HarmonyInstance.Patch(verifyShippedFiles, prefix: new HarmonyMethod(prefix));
                }

                return;
            }

            var loadDatabaseAsync = importerType.GetMethod(
                "LoadDatabaseAsync",
                BindingFlags.Instance | BindingFlags.Public,
                binder: null,
                types: new[] { typeof(bool), typeof(CancellationToken) },
                modifiers: null
            );

            if (loadDatabaseAsync is not null)
            {
                if (!HasOwnPrefix(loadDatabaseAsync))
                {
                    var prefix = typeof(DatabaseVerificationBypassPatch).GetMethod(
                        nameof(DisableLoadDatabaseVerificationPrefix),
                        BindingFlags.Static | BindingFlags.NonPublic
                    )!;

                    HarmonyInstance.Patch(loadDatabaseAsync, prefix: new HarmonyMethod(prefix));
                }

                return;
            }

            if (throwIfUnsupported)
            {
                throw new MissingMethodException(
                    importerType.FullName,
                    "VerifyShippedFiles() or LoadDatabaseAsync(bool, CancellationToken)"
                );
            }
        }
    }

    private static bool HasOwnPrefix(MethodBase targetMethod)
    {
        var patchInfo = Harmony.GetPatchInfo(targetMethod);
        if (patchInfo is null)
        {
            return false;
        }

        foreach (var prefix in patchInfo.Prefixes)
        {
            if (string.Equals(prefix.owner, HarmonyId, StringComparison.Ordinal))
            {
                return true;
            }
        }

        return false;
    }

    private static bool SkipVerifyShippedFilesPrefix()
    {
        RiskNotice.WriteOnce();
        return false;
    }

    private static void DisableLoadDatabaseVerificationPrefix(ref bool shouldVerifyDatabase)
    {
        if (shouldVerifyDatabase)
        {
            RiskNotice.WriteOnce();
        }

        shouldVerifyDatabase = false;
    }
}
