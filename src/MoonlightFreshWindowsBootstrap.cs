using System;
using System.Diagnostics;
using System.IO;
using System.Security.Principal;
using System.Windows.Forms;

internal static class MoonlightFreshWindowsBootstrap
{
    [STAThread]
    private static int Main(string[] args)
    {
        string root = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(root, "Install-MoonlightFreshWindows.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Missing installer script:\r\n" + script, "Moonlight Fresh Windows Bootstrap", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 2;
        }

        string powerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
        string arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"";
        if (args != null && args.Length > 0)
        {
            arguments += " " + string.Join(" ", Array.ConvertAll(args, QuoteArgument));
        }

        ProcessStartInfo psi = new ProcessStartInfo
        {
            FileName = powerShell,
            Arguments = arguments,
            UseShellExecute = true,
            WorkingDirectory = root
        };

        bool noElevate = HasArgument(args, "-NoElevate") || HasArgument(args, "/NoElevate");
        if (!noElevate && !IsAdministrator())
        {
            psi.Verb = "runas";
        }

        try
        {
            using (Process process = Process.Start(psi))
            {
                if (process == null)
                {
                    return 3;
                }
                process.WaitForExit();
                return process.ExitCode;
            }
        }
        catch (System.ComponentModel.Win32Exception)
        {
            return 1223;
        }
    }

    private static bool IsAdministrator()
    {
        using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
        {
            WindowsPrincipal principal = new WindowsPrincipal(identity);
            return principal.IsInRole(WindowsBuiltInRole.Administrator);
        }
    }

    private static bool HasArgument(string[] args, string expected)
    {
        if (args == null)
        {
            return false;
        }
        foreach (string arg in args)
        {
            if (string.Equals(arg, expected, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }
        return false;
    }

    private static string QuoteArgument(string value)
    {
        if (string.IsNullOrEmpty(value))
        {
            return "\"\"";
        }
        if (value.IndexOfAny(new[] { ' ', '\t', '"', '\'' }) < 0)
        {
            return value;
        }
        return "\"" + value.Replace("\"", "\\\"") + "\"";
    }
}
