# TASK-020: existing QA account only. No registration/booking/payment writes.
# Password remains in this process/child environment only; never arguments/files.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
$window = New-Object Windows.Window
$window.Title = 'EventHub TASK-020 — QA STAFF password'
$window.Width = 620
$window.Height = 210
$window.WindowStartupLocation = 'CenterScreen'
$window.Topmost = $true
$panel = New-Object Windows.Controls.StackPanel
$panel.Margin = '20'
$label = New-Object Windows.Controls.TextBlock
$label.Text = "task019-qa-20261127t162533z-2dfba9.staff@example.test`nStaff event/detail/stats/ticket GET only. No check-in POST."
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
  $env:EVENTHUB_TEST_EMAIL = 'task019-qa-20261127t162533z-2dfba9.staff@example.test'
  $env:EVENTHUB_TEST_PASSWORD = $passwordBox.Password
  $passwordBox.Clear()
  $env:EVENTHUB_RUN_STAFF_MANUAL_QA = 'true'
  Push-Location (Split-Path $PSScriptRoot -Parent)
  try {
    flutter test test/live/staff_manual_readonly_test.dart --no-pub *> "$env:TEMP/eventhub020-manual-live.txt"
    $resultCode = $LASTEXITCODE
    Get-Content "$env:TEMP/eventhub020-manual-live.txt" -Tail 15
  } finally { Pop-Location }
} finally {
  Remove-Item Env:EVENTHUB_TEST_PASSWORD -ErrorAction SilentlyContinue
  Remove-Item Env:EVENTHUB_TEST_EMAIL -ErrorAction SilentlyContinue
  Remove-Item Env:EVENTHUB_RUN_STAFF_MANUAL_QA -ErrorAction SilentlyContinue
}
exit $resultCode
