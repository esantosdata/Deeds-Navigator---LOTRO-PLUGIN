using System;
using System.Diagnostics;
using System.IO;
using System.Management.Automation;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

public static class DeedsNavigatorInstalled
{
    public static int Run(string command)
    {
        string root = AppDomain.CurrentDomain.BaseDirectory;
        try
        {
            if (command == "--configure")
            {
                using (var setup = StartBridge(root, "configure"))
                {
                    if (!setup.WaitForExit(15000)) return 1;
                    if (setup.ExitCode != 0) return setup.ExitCode;
                }
                using (var sync = StartHistory(root, GameRunning(root)))
                {
                    return sync.WaitForExit(15000) ? sync.ExitCode : 1;
                }
            }
            if (command == "--worker")
            {
                var folders = ReadFolders(root);
                using (var shell = PowerShell.Create())
                {
                    shell.AddScript(Resource("watch_minimap.ps1"))
                        .AddParameter("GameRoot", folders[0])
                        .AddParameter("PluginData", Path.Combine(folders[1], "PluginData"))
                        .AddParameter("EmbeddedOcr", Resource("hud_ocr.ps1"))
                        .AddParameter("HistoryBridge", root)
                        .AddParameter("Background", true);
                    shell.Invoke();
                    if (shell.Streams.Error.Count > 0)
                        throw new InvalidOperationException(shell.Streams.Error[0].ToString());
                }
                return 0;
            }
        }
        catch (Exception error)
        {
            using (var output = new StreamWriter(Console.OpenStandardError(), new UTF8Encoding(false)))
                output.WriteLine(error.Message);
        }
        return 1;
    }

    public static ProcessStartInfo WorkerStart()
    {
        return new ProcessStartInfo(Application.ExecutablePath, "--worker")
        {
            WorkingDirectory = AppDomain.CurrentDomain.BaseDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardError = true,
            StandardErrorEncoding = Encoding.UTF8
        };
    }

    public static Process StartHistory(string root, bool gameRunning)
    {
        return StartBridge(root, "sync", gameRunning ? "running" : "closed");
    }

    public static void OpenHistory(string root)
    {
        MessageBox.Show(
            "Entre no mundo com o personagem que deseja importar. No LOTRO Companion, abra " +
            "Misc → Import from LOTRO, marque Deeds Status e Quests Status e clique em Refresh → Start.\n\n" +
            "O auxiliar repassa o histórico ao diário. Em uma conta nova, saia do jogo após esse primeiro import " +
            "para preparar o carregamento automático na próxima entrada.",
            "Importar histórico", MessageBoxButtons.OK, MessageBoxIcon.Information);
        var program = Path.Combine(root, "Companion", "LotRO Companion.exe");
        var info = new ProcessStartInfo(program)
        {
            UseShellExecute = true,
            WorkingDirectory = Path.GetDirectoryName(program)
        };
        using (Process.Start(info)) { }
    }

    private static string[] ReadFolders(string root)
    {
        var lines = File.ReadAllLines(Path.Combine(root, "folders.txt"), Encoding.UTF8);
        if (lines.Length != 2) throw new InvalidDataException("As pastas do LOTRO precisam ser configuradas pelo instalador.");
        return lines;
    }

    private static bool GameRunning(string root)
    {
        var client = Path.Combine(ReadFolders(root)[0], "x64", "lotroclient64.exe");
        bool running = false;
        foreach (var process in Process.GetProcessesByName("lotroclient64"))
        {
            using (process)
            {
                try { running |= string.Equals(process.MainModule.FileName, client, StringComparison.OrdinalIgnoreCase); }
                catch (InvalidOperationException) { }
                catch (System.ComponentModel.Win32Exception) { running = true; }
            }
        }
        return running;
    }

    private static Process StartBridge(string root, string command, string mode = "")
    {
        var bridge = Path.Combine(root, "Runtime", "bridge.pyc");
        string arguments = "-B -X utf8 " + Quote(bridge) + " " + command + " " + Quote(root) + " " + mode;
        return Process.Start(new ProcessStartInfo(Path.Combine(root, "Runtime", "python.exe"), arguments)
        {
            WorkingDirectory = root,
            UseShellExecute = false,
            CreateNoWindow = true
        });
    }

    private static string Quote(string path)
    {
        int trailingSlashes = path.Length - path.TrimEnd('\\').Length;
        return "\"" + path + new string('\\', trailingSlashes) + "\"";
    }

    private static string Resource(string name)
    {
        using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        using (var reader = new StreamReader(stream, Encoding.UTF8))
            return reader.ReadToEnd();
    }
}
