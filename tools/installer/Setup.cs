using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

[assembly: AssemblyTitle("Instalador do Deeds Navigator")]
[assembly: AssemblyProduct("Deeds Navigator")]
[assembly: AssemblyCompany("Hyperz")]
[assembly: AssemblyVersion("0.3.7.0")]

internal static class Setup
{
    internal const string ProgramName = "Deeds Navigator.exe";
    private const string PluginName = "DeedsNavigator";

    [STAThread]
    private static void Main()
    {
        bool first;
        using (var instance = new Mutex(true, @"Local\DeedsNavigatorSetup", out first))
        {
            if (!first) return;
            try
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new SetupWindow());
            }
            finally { instance.ReleaseMutex(); }
        }
    }

    internal static string DefaultGameFolder()
    {
        var programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        string[] candidates =
        {
            Path.Combine(programs, "StandingStoneGames", "The Lord of the Rings Online"),
            Path.Combine(programs, "Steam", "steamapps", "common", "Lord of the Rings Online"),
            Path.Combine(Path.GetPathRoot(Environment.SystemDirectory), "LOTRO")
        };
        return Array.Find(candidates, GameFolderIsValid) ?? "";
    }

    internal static bool GameFolderIsValid(string folder)
    {
        return File.Exists(Path.Combine(folder, "x64", "lotroclient64.exe"));
    }

    internal static Stream Payload()
    {
        return Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip");
    }

    internal static void Install(
        string gameFolder, string documents, string appFolder, string desktop, Action<int> progress)
    {
        if (!Path.IsPathRooted(gameFolder) || !Path.IsPathRooted(documents))
            throw new InvalidOperationException("Selecione a pasta do jogo e a pasta de dados do LOTRO.");
        gameFolder = Path.GetFullPath(gameFolder);
        documents = Path.GetFullPath(documents);
        if (!GameFolderIsValid(gameFolder))
            throw new InvalidOperationException("Selecione a pasta do LOTRO que contém a pasta x64.");

        var files = Path.Combine(appFolder, "Program");
        var plugins = Path.Combine(documents, "Plugins");
        var plugin = Path.Combine(plugins, PluginName);
        if (Directory.Exists(files) && !File.Exists(Path.Combine(files, ProgramName)))
            throw new IOException("A pasta do auxiliar já está em uso por outro aplicativo.");
        if (Directory.Exists(plugin) && !File.Exists(Path.Combine(plugin, PluginName + ".plugin")))
            throw new IOException("A pasta DeedsNavigator já está em uso por outro plugin.");

        var id = Guid.NewGuid().ToString("N");
        var programStage = Path.Combine(appFolder, "install-" + id);
        var pluginStage = Path.Combine(documents, "DeedsNavigator-install-" + id);
        var oldProgram = Path.Combine(appFolder, "previous-" + id);
        var oldPlugin = Path.Combine(documents, "DeedsNavigator-previous-" + id);
        bool programMoved = false;
        bool pluginMoved = false;
        try
        {
            Directory.CreateDirectory(programStage);
            Directory.CreateDirectory(pluginStage);
            Directory.CreateDirectory(plugins);
            Extract(programStage, pluginStage, progress);
            File.WriteAllLines(Path.Combine(programStage, "folders.txt"),
                new[] { gameFolder, documents }, new UTF8Encoding(false));

            if (Directory.Exists(files)) Directory.Move(files, oldProgram);
            Directory.Move(programStage, files);
            programMoved = true;
            if (Directory.Exists(plugin)) Directory.Move(plugin, oldPlugin);
            Directory.Move(pluginStage, plugin);
            pluginMoved = true;

            Configure(files);
            SaveShortcut(files, desktop);
            progress(100);
        }
        catch
        {
            if (pluginMoved) Directory.Move(plugin, pluginStage);
            if (Directory.Exists(oldPlugin)) Directory.Move(oldPlugin, plugin);
            if (programMoved) Directory.Move(files, programStage);
            if (Directory.Exists(oldProgram)) Directory.Move(oldProgram, files);
            throw;
        }
        finally
        {
            RemoveStaging(programStage);
            RemoveStaging(pluginStage);
        }

        // The previous plugin is retained outside Plugins so existing manual customizations
        // remain available without presenting duplicate manifests in the game.
        RemoveStaging(oldProgram);
    }

    private static void Extract(string program, string plugin, Action<int> progress)
    {
        using (var source = Payload())
        using (var archive = new ZipArchive(source, ZipArchiveMode.Read))
        {
            int count = 0;
            foreach (var entry in archive.Entries)
            {
                if (entry.Name.Length == 0) continue;
                int separator = entry.FullName.IndexOf('/');
                if (separator < 0) throw new InvalidDataException("Arquivo de instalação inválido.");
                var group = entry.FullName.Substring(0, separator);
                var root = group == "Program" ? program : group == "Plugin" ? plugin : null;
                if (root == null) throw new InvalidDataException("Pasta de instalação inválida.");
                var destination = Path.GetFullPath(Path.Combine(root, entry.FullName.Substring(separator + 1)));
                if (!destination.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("Caminho fora da pasta de instalação.");
                Directory.CreateDirectory(Path.GetDirectoryName(destination));
                using (var input = entry.Open())
                using (var output = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    input.CopyTo(output);
                if (++count % 20 == 0) progress(count * 96 / archive.Entries.Count);
            }
        }
    }

    private static void Configure(string folder)
    {
        var command = new ProcessStartInfo(Path.Combine(folder, ProgramName), "--configure")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = folder
        };
        using (var process = Process.Start(command))
        {
            if (!process.WaitForExit(35000) || process.ExitCode != 0)
                throw new InvalidOperationException("Não foi possível preparar o Companion e o carregamento do plugin.");
        }
    }

    private static void SaveShortcut(string folder, string desktop)
    {
        var executable = Path.Combine(folder, ProgramName);
        dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
        dynamic shortcut = shell.CreateShortcut(Path.Combine(desktop, "Deeds Navigator.lnk"));
        shortcut.TargetPath = executable;
        shortcut.WorkingDirectory = folder;
        shortcut.IconLocation = executable + ",0";
        shortcut.Description = "Deeds Navigator para LOTRO";
        shortcut.Save();
    }

    private static void RemoveStaging(string path)
    {
        try
        {
            if (Directory.Exists(path)) Directory.Delete(path, true);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}

internal sealed class SetupWindow : Form
{
    private readonly TextBox gamePath;
    private readonly TextBox documentsPath;
    private readonly Button gameBrowse;
    private readonly Button documentsBrowse;
    private readonly Button install;
    private readonly Label status;
    private readonly ProgressBar progress;
    private bool installed;
    private bool installing;

    internal SetupWindow()
    {
        Text = "Deeds Navigator";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        StartPosition = FormStartPosition.CenterScreen;
        AutoScaleMode = AutoScaleMode.Font;
        Font = new Font("Segoe UI", 10);
        BackColor = Color.FromArgb(251, 249, 245);
        ForeColor = Color.FromArgb(47, 37, 29);
        ClientSize = new Size(660, 354);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;

        var header = new Panel
        {
            Bounds = new Rectangle(20, 14, 620, 106),
            BackgroundImage = HeaderArtwork(),
            BackgroundImageLayout = ImageLayout.Stretch
        };
        header.Controls.Add(new Label
        {
            Text = "Deeds Navigator",
            Bounds = new Rectangle(40, 25, 485, 42),
            Font = new Font("Georgia", 24),
            BackColor = Color.Transparent
        });
        header.Controls.Add(new Label
        {
            Text = "Diário de conquistas para LOTRO  ·  Hyperz",
            Bounds = new Rectangle(44, 69, 490, 20),
            BackColor = Color.Transparent
        });
        Controls.Add(header);

        gamePath = AddFolder("Pasta do jogo", Setup.DefaultGameFolder(), 132, out gameBrowse);
        documentsPath = AddFolder("Pasta de dados do LOTRO (Documentos)", Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
            "The Lord of the Rings Online"), 197, out documentsBrowse);
        status = new Label
        {
            Text = "Instala o plugin e o LOTRO Companion e cria um atalho na área de trabalho.",
            Bounds = new Rectangle(24, 266, 612, 38),
            ForeColor = Color.FromArgb(81, 68, 55)
        };
        progress = new ProgressBar { Bounds = new Rectangle(24, 319, 444, 10), Visible = false };
        install = new Button
        {
            Text = "Instalar",
            Bounds = new Rectangle(494, 306, 143, 35),
            BackColor = Color.FromArgb(31, 46, 82),
            ForeColor = Color.White,
            FlatStyle = FlatStyle.Flat
        };
        install.FlatAppearance.BorderColor = Color.FromArgb(31, 46, 82);
        install.Click += InstallClicked;
        Controls.Add(status);
        Controls.Add(progress);
        Controls.Add(install);
        AcceptButton = install;
        FormClosing += (_, args) => { if (installing) args.Cancel = true; };
    }

    private TextBox AddFolder(string label, string value, int top, out Button browse)
    {
        Controls.Add(new Label { Text = label, Bounds = new Rectangle(24, top, 500, 22) });
        var path = new TextBox { Text = value, Bounds = new Rectangle(24, top + 25, 501, 29) };
        browse = new Button { Text = "Procurar…", Bounds = new Rectangle(537, top + 24, 100, 28) };
        browse.Click += (_, args) =>
        {
            using (var browser = new FolderBrowserDialog { Description = label, SelectedPath = path.Text })
                if (browser.ShowDialog(this) == DialogResult.OK) path.Text = browser.SelectedPath;
        };
        Controls.Add(path);
        Controls.Add(browse);
        return path;
    }

    private async void InstallClicked(object sender, EventArgs args)
    {
        if (installed) { Close(); return; }
        string game = gamePath.Text.Trim();
        string documents = documentsPath.Text.Trim();
        if (game.Length == 0 || documents.Length == 0)
        {
            status.Text = "Selecione a pasta do jogo e a pasta de dados do LOTRO.";
            return;
        }
        installing = true;
        install.Enabled = gamePath.Enabled = documentsPath.Enabled = gameBrowse.Enabled = documentsBrowse.Enabled = false;
        progress.Value = 0;
        progress.Visible = true;
        status.Text = "Instalando o Deeds Navigator…";
        var app = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Deeds Navigator");
        var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
        var report = new Progress<int>(value => progress.Value = value);
        try
        {
            await Task.Run(() => Setup.Install(game, documents, app, desktop, ((IProgress<int>)report).Report));
            installed = true;
            status.Text = "Abra o atalho na área de trabalho e entre no LOTRO. "
                + "Use Importar histórico no ícone da bandeja para trazer conquistas anteriores.";
            install.Text = "Fechar";
        }
        catch (Exception error)
        {
            progress.Visible = false;
            status.Text = error.Message;
            gamePath.Enabled = documentsPath.Enabled = gameBrowse.Enabled = documentsBrowse.Enabled = true;
        }
        finally
        {
            installing = false;
            install.Enabled = true;
        }
    }

    private static Image HeaderArtwork()
    {
        using (var resource = Assembly.GetExecutingAssembly().GetManifestResourceStream("setup-header.png"))
        using (var original = Image.FromStream(resource))
            return new Bitmap(original);
    }
}
