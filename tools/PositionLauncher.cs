using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using UiTimer = System.Windows.Forms.Timer;

internal static class PositionLauncher
{
    private const string Title = "Deeds Navigator";

    [STAThread]
    private static int Main(string[] args)
    {
#if PACKAGED_INSTALL
        if (args.Length == 1) return DeedsNavigatorInstalled.Run(args[0]);
#endif
        bool firstInstance;
        using (var instance = new Mutex(true, @"Local\DeedsNavigatorPositionLauncher", out firstInstance))
        {
            if (!firstInstance) return 0;

            try
            {
                Application.EnableVisualStyles();
                var root = AppDomain.CurrentDomain.BaseDirectory;
                Action importHistory = null;
#if PACKAGED_INSTALL
                var info = DeedsNavigatorInstalled.WorkerStart();
                importHistory = () => DeedsNavigatorInstalled.OpenHistory(root);
#else
                var script = Path.Combine(root, "tools", "watch_minimap.ps1");
                if (!File.Exists(script)) throw new FileNotFoundException("Faltou o auxiliar na pasta tools.", script);

                var info = new ProcessStartInfo
                {
                    FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                    Arguments = "-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File \"" + script + "\" -Background",
                    WorkingDirectory = root,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardError = true,
                    StandardErrorEncoding = Encoding.UTF8
                };
#endif

                using (var stop = new EventWaitHandle(false, EventResetMode.ManualReset, @"Local\DeedsNavigatorPositionStop"))
                using (var icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath))
                {
                    stop.Reset();
                    using (var worker = Process.Start(info))
                    {
                        if (worker == null) throw new InvalidOperationException("O auxiliar de posição não iniciou.");
                        try
                        {
                            using (var tray = new PositionTray(worker, stop, icon, importHistory))
                            {
                                Application.Run(tray);
                            }
                        }
                        finally
                        {
                            stop.Set();
                            if (!worker.WaitForExit(2500)) worker.Kill();
                        }
                    }
                }
            }
            catch (Exception error)
            {
                ShowError(error.Message);
                return 1;
            }
        }
        return 0;
    }

    private static void ShowError(string message)
    {
        MessageBox.Show(message, Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);
    }

    private sealed class PositionTray : ApplicationContext
    {
        private readonly NotifyIcon notice;
        private readonly ContextMenuStrip menu;
        private readonly UiTimer monitor;

        public PositionTray(Process worker, EventWaitHandle stop, Icon icon, Action importHistory)
        {
            menu = new ContextMenuStrip();
            if (importHistory != null)
            {
                menu.Items.Add("Importar histórico", null, (sender, args) =>
                {
                    try { importHistory(); }
                    catch (Exception error) { ShowError(error.Message); }
                });
                menu.Items.Add(new ToolStripSeparator());
            }
            menu.Items.Add("Encerrar auxiliar", null, (sender, args) => ExitThread());
            notice = new NotifyIcon
            {
                Icon = icon ?? SystemIcons.Application,
                Text = Title + " | Posição em segundo plano",
                ContextMenuStrip = menu,
                Visible = true
            };
            monitor = new UiTimer { Interval = 400 };
            monitor.Tick += (sender, args) =>
            {
                if (!worker.HasExited) return;
                monitor.Stop();
                if (!stop.WaitOne(0))
                {
                    string message = worker.StandardError.ReadToEnd().Trim();
                    ShowError(message.Length > 0 ? message : "O auxiliar de posição foi encerrado.");
                }
                ExitThread();
            };
            monitor.Start();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                monitor.Dispose();
                notice.Dispose();
                menu.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
