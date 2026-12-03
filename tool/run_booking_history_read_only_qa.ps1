# TASK-016: existing QA account only. No registration/booking/payment writes.
# Password remains in this process/child environment only; never arguments/files.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
$window = New-Object Windows.Window
$window.Title = 'EventHub TASK-016 — QA CUSTOMER password'
$window.Width = 440
$window.Height = 210
$window.WindowStartupLocation = 'CenterScreen'
$window.Topmost = $true
$panel = New-Object Windows.Controls.StackPanel
$panel.Margin = '20'
$label = New-Object Windows.Controls.TextBlock
$label.Text = "task011.qa.customer@example.test`nRead-only booking history/detail GET; no booking/payment creation."
$label.Margin = '0,0,0,12'
$panel.Children.Add($label) | Out-Null
$passwordBox = New-Object Windows.Controls.PasswordBox
$passwordBox.Margin = '0,0,0,12'
$panel.Children.Add($passwordBox) | Out-Null
$button = New-Object Windows.Controls.Button
$button.Content = 'Run QA verification'
$button.IsDefault = $true
$button.Add_Click({ if ($passwordBox.Password.Length -gt 0) { $window.DialogResult = $true } })
$panel.Children.Add($button) | Out-Null
$window.Content = $panel
$window.Add_ContentRendered({ $passwordBox.Focus() | Out-Null })
if ($window.ShowDialog() -ne $true) { Write-Output 'QA password entry cancelled; test NOT RUN'; exit 2 }
try {
  $env:EVENTHUB_TEST_EMAIL = 'task011.qa.customer@example.test'
  $env:EVENTHUB_TEST_PASSWORD = $passwordBox.Password
  $passwordBox.Clear()
  $env:EVENTHUB_RUN_BOOKING_HISTORY_QA = 'true'
  Push-Location (Split-Path $PSScriptRoot -Parent)
  try {
    flutter test test/live/booking_history_backend_test.dart --no-pub *> "$env:TEMP/eventhub016-live.txt"
    $resultCode = $LASTEXITCODE
    Get-Content "$env:TEMP/eventhub016-live.txt" -Tail 15
  } finally { Pop-Location }
} finally {
  Remove-Item Env:EVENTHUB_TEST_PASSWORD -ErrorAction SilentlyContinue
  Remove-Item Env:EVENTHUB_TEST_EMAIL -ErrorAction SilentlyContinue
  Remove-Item Env:EVENTHUB_RUN_BOOKING_HISTORY_QA -ErrorAction SilentlyContinue
}
exit $resultCode
