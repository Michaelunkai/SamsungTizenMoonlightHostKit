using Microsoft.Win32;
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace MoonlightSetupGuardian
{
    internal static class Program
    {
        private const string MutexName = "Global\\MichaMoonlightSetupGuardian";

        [STAThread]
        private static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool ownsMutex;
            using (var mutex = new Mutex(true, MutexName, out ownsMutex))
            {
                if (!ownsMutex)
                {
                    return;
                }

                using (var app = new TrayGuardian(args ?? new string[0]))
                {
                    Application.Run(app);
                }
            }
        }
    }

    internal sealed class TrayGuardian : ApplicationContext
    {
        private const string RecoveryRoot = @"F:\backup\windowsapps\install\SamsungTvMoonlightRecovery";
        private const string AppsJson = @"C:\Program Files\Sunshine\config\apps.json";
        private const string RunValueName = "MoonlightSetupGuardian";
        private readonly NotifyIcon notifyIcon;
        private readonly System.Windows.Forms.Timer verifyTimer;
        private readonly string logPath;
        private bool busy;
        private bool exitRequested;

        public TrayGuardian(string[] args)
        {
            Directory.CreateDirectory(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "logs"));
            logPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "logs", "guardian.log");

            var menu = new ContextMenuStrip();
            menu.Items.Add("Verify now", null, async (s, e) => await RunGuardAsync(false));
            menu.Items.Add("Repair now", null, async (s, e) => await RunGuardAsync(true));
            menu.Items.Add("Open log", null, (s, e) => OpenLog());
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Exit", null, (s, e) => ExitGuardian());

            notifyIcon = new NotifyIcon
            {
                Icon = LoadProjectIcon(),
                Text = "Moonlight setup guardian: starting",
                ContextMenuStrip = menu,
                Visible = true
            };

            verifyTimer = new System.Windows.Forms.Timer { Interval = 5 * 60 * 1000 };
            verifyTimer.Tick += async (s, e) => await RunGuardAsync(false);

            InstallStartup();
            RunGuardAsync(true).ContinueWith(task => Log("Initial guard task faulted: " + task.Exception), TaskContinuationOptions.OnlyOnFaulted);
            verifyTimer.Start();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                verifyTimer.Stop();
                verifyTimer.Dispose();
                notifyIcon.Visible = false;
                notifyIcon.Dispose();
            }

            base.Dispose(disposing);
        }

        private async Task RunGuardAsync(bool repairAllowed)
        {
            if (busy || exitRequested)
            {
                return;
            }

            busy = true;
            SetStatus("Moonlight setup guardian: checking", SystemIcons.Information);

            try
            {
                await Task.Run(() => RunGuard(repairAllowed));
                SetStatus("Moonlight setup guardian: working", LoadProjectIcon());
            }
            catch (Exception ex)
            {
                Log("FAILED: " + ex);
                SetStatus("Moonlight setup guardian: needs attention", SystemIcons.Error);
            }
            finally
            {
                busy = false;
            }
        }

        private void RunGuard(bool repairAllowed)
        {
            Log("=== Guardian pass repairAllowed=" + repairAllowed + " ===");
            InstallStartup();
            StopWindowGuard();
            RemovePrimaryForcingFromSunshineApps();
            RunPowerShellScript("Ensure-PCMonitor4K160.ps1", "-VerifyOnly", false);
            VerifyPrimaryExistsWithoutChangingIt();

            var activeStream = GetActiveEncoderSessions() > 0;
            if (repairAllowed && !activeStream)
            {
                RunPowerShellScript("Recover-SamsungTvMoonlight.ps1", "-NoElevate", false);
            }
            else
            {
                RunPowerShellScript("Recover-SamsungTvMoonlight.ps1", "-VerifyOnly -NoElevate", false);
            }

            RunPowerShellScript("Test-MoonlightPerformanceReadiness.ps1", "-PingCount 5", false);
            Log("Guardian pass complete.");
        }

        private void StopWindowGuard()
        {
            var script = Path.Combine(RecoveryRoot, "Stop-MoonlightVddWindowGuard.ps1");
            if (File.Exists(script))
            {
                RunPowerShellScript("Stop-MoonlightVddWindowGuard.ps1", "", true);
            }
        }

        private void RemovePrimaryForcingFromSunshineApps()
        {
            if (!File.Exists(AppsJson))
            {
                Log("apps.json missing; recovery will recreate it if repair runs.");
                return;
            }

            var command = "$appsPath='C:\\Program Files\\Sunshine\\config\\apps.json'; " +
                          "$apps=Get-Content -Raw -LiteralPath $appsPath | ConvertFrom-Json; " +
                          "foreach($app in $apps.apps){ if($app.'prep-cmd'){ " +
                          "$app.'prep-cmd'=@($app.'prep-cmd' | Where-Object { " +
                          "($_.do -notmatch 'Set-MoonlightVddPrimary|Restore-PhysicalDisplayPrimary|WindowGuard') -and " +
                          "($_.undo -notmatch 'Set-MoonlightVddPrimary|Restore-PhysicalDisplayPrimary|WindowGuard') }) } }; " +
                          "$utf8NoBom=New-Object System.Text.UTF8Encoding($false); " +
                          "[IO.File]::WriteAllText($appsPath, ($apps | ConvertTo-Json -Depth 100), $utf8NoBom); " +
                          "Write-Output 'APP_PRIMARY_FORCING_REMOVED'";
            RunHiddenProcess(PowerShellPath(), "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command " + Quote(command), false);
        }

        private void VerifyPrimaryExistsWithoutChangingIt()
        {
            var command = "Add-Type -AssemblyName System.Windows.Forms; " +
                          "$screens=[System.Windows.Forms.Screen]::AllScreens; " +
                          "$primary=$screens | Where-Object { $_.Primary } | Select-Object -First 1; " +
                          "if(-not $primary){ throw 'NO_PRIMARY_DISPLAY_FOUND' }; " +
                          "$summary=($screens | ForEach-Object { '{0}:{1}x{2}:Primary={3}' -f $_.DeviceName,$_.Bounds.Width,$_.Bounds.Height,$_.Primary }) -join '; '; " +
                          "Write-Output ('PRIMARY_DISPLAY_VERIFIED_NO_CHANGE ' + $primary.DeviceName + ' ' + $summary)";
            RunHiddenProcess(PowerShellPath(), "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command " + Quote(command), false);
        }

        private void RunPowerShellScript(string scriptName, string arguments, bool ignoreFailure)
        {
            var script = Path.Combine(RecoveryRoot, scriptName);
            if (!File.Exists(script))
            {
                throw new FileNotFoundException("Missing recovery script", script);
            }

            var arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " + Quote(script);
            if (!string.IsNullOrWhiteSpace(arguments))
            {
                arg += " " + arguments;
            }

            RunHiddenProcess(PowerShellPath(), arg, ignoreFailure);
        }

        private int GetActiveEncoderSessions()
        {
            try
            {
                var output = RunHiddenProcess("nvidia-smi.exe", "--query-gpu=encoder.stats.sessionCount --format=csv,noheader,nounits", true);
                var firstLine = output.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
                int count;
                if (int.TryParse(firstLine, out count))
                {
                    return count;
                }
            }
            catch
            {
                // NVIDIA query is advisory only; repair scripts still verify the real Sunshine setup.
            }

            return 0;
        }

        private string RunHiddenProcess(string fileName, string arguments, bool ignoreFailure)
        {
            Log("> " + fileName + " " + arguments);
            var psi = new ProcessStartInfo
            {
                FileName = fileName,
                Arguments = arguments,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };

            using (var process = Process.Start(psi))
            {
                if (process == null)
                {
                    throw new InvalidOperationException("Unable to start process: " + fileName);
                }

                var stdout = process.StandardOutput.ReadToEnd();
                var stderr = process.StandardError.ReadToEnd();
                process.WaitForExit();
                Log(stdout.Trim());
                if (!string.IsNullOrWhiteSpace(stderr))
                {
                    Log("stderr: " + stderr.Trim());
                }

                if (process.ExitCode != 0 && !ignoreFailure)
                {
                    throw new InvalidOperationException(fileName + " failed with exit " + process.ExitCode + ": " + stderr + stdout);
                }

                return stdout;
            }
        }

        private void InstallStartup()
        {
            var exe = Application.ExecutablePath;
            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true))
            {
                if (key == null)
                {
                    throw new InvalidOperationException("Unable to open HKCU Run key.");
                }

                key.SetValue(RunValueName, Quote(exe), RegistryValueKind.String);
            }

            Log("Startup registered: " + exe);
        }

        private static string PowerShellPath()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\WindowsPowerShell\v1.0\powershell.exe");
        }

        private static string Quote(string value)
        {
            return "\"" + value.Replace("\"", "\\\"") + "\"";
        }

        private static Icon LoadProjectIcon()
        {
            var iconPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "MoonlightSetupGuardian.ico");
            if (File.Exists(iconPath))
            {
                return new Icon(iconPath);
            }

            return SystemIcons.Application;
        }

        private void SetStatus(string text, Icon icon)
        {
            notifyIcon.Text = text.Length > 63 ? text.Substring(0, 63) : text;
            notifyIcon.Icon = icon;
        }

        private void OpenLog()
        {
            if (!File.Exists(logPath))
            {
                File.WriteAllText(logPath, "");
            }

            Process.Start(new ProcessStartInfo { FileName = logPath, UseShellExecute = true });
        }

        private void ExitGuardian()
        {
            exitRequested = true;
            verifyTimer.Stop();
            notifyIcon.Visible = false;
            ExitThread();
        }

        private void Log(string text)
        {
            if (string.IsNullOrWhiteSpace(text))
            {
                return;
            }

            File.AppendAllText(logPath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + text + Environment.NewLine);
        }
    }
}
