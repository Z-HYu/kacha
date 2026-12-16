$ErrorActionPreference = 'Stop'
$exe = Join-Path $PSScriptRoot '..\apps\kacha\build\windows\x64\runner\Release\kacha.exe'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class KachaWindowTest {
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")]
  private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint message,
    UIntPtr command, IntPtr data, uint flags, uint timeout, out UIntPtr result);
  public static bool CloseFromTitleBar(IntPtr hwnd) {
    // WM_SYSCOMMAND / SC_CLOSE goes to the runner, not the Flutter child.
    return SendMessageTimeout(hwnd, 0x0112, new UIntPtr(0xF060u), IntPtr.Zero,
      2, 5000, out _) != IntPtr.Zero;
  }
}
'@
$app = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -PassThru
try {
  $deadline = [DateTime]::UtcNow.AddSeconds(45)
  do {
    Start-Sleep -Milliseconds 200
    $app.Refresh()
    if ($app.HasExited) { throw "Kacha exited at startup ($($app.ExitCode))" }
    $window = $app.MainWindowHandle
  } until ($window -ne [IntPtr]::Zero -or [DateTime]::UtcNow -ge $deadline)
  if (![KachaWindowTest]::IsWindowVisible($window)) { throw 'No visible Kacha window' }

  if (![KachaWindowTest]::CloseFromTitleBar($window)) { throw 'Kacha did not respond to Close' }
  Start-Sleep -Milliseconds 500
  if ($app.HasExited -or ![KachaWindowTest]::IsWindow($window)) {
    throw 'Close destroyed the workspace instead of keeping it available in the background'
  }
  if ([KachaWindowTest]::IsWindowVisible($window)) { throw 'Close left the main window visible' }
  Write-Host 'PASS: SC_CLOSE hid the Kacha top-level window and kept the process running.'
} finally {
  if (!$app.HasExited) {
    $app.Kill()
    $app.WaitForExit()
  }
  $app.Dispose()
}
