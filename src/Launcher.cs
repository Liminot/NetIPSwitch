using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

namespace NetIPSwitch
{
    internal static class Program
    {
        [STAThread]
        private static int Main()
        {
            string appDir = Path.GetDirectoryName(typeof(Program).Assembly.Location);
            string script = Path.Combine(appDir, "src", "NetIPSwitch.ps1");
            if (!File.Exists(script))
            {
                MessageBox.Show("找不到主程序：\r\n" + script, "倍福控制器连接工具", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            var start = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe"),
                Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"",
                WorkingDirectory = appDir,
                UseShellExecute = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            try
            {
                Process.Start(start);
                return 0;
            }
            catch (Exception ex)
            {
                MessageBox.Show("程序启动失败：\r\n" + ex.Message, "倍福控制器连接工具", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}
