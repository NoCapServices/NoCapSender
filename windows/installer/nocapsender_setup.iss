#define MyAppName "NoCapSender"
#define MyAppPublisher "NoCap Services"
#define MyAppExeName "NoCapSender.exe"

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

#ifndef MySourceDir
  #define MySourceDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef MyOutputDir
  #define MyOutputDir "..\..\dist"
#endif

[Setup]
AppId={{8F9F4D4E-12D2-4A98-B8A5-6E40A1E48290}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
OutputDir={#MyOutputDir}
OutputBaseFilename=NoCapSender-v{#MyAppVersion}-Windows-x64-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "sendtoicon"; Description: "Add NoCapSender to Windows Explorer 'Send to' right-click menu"; GroupDescription: "Explorer integration:"
Name: "firewallrule"; Description: "Allow NoCapSender through Windows Defender Firewall (TCP 48290 & UDP 48291)"; GroupDescription: "Network & Discovery:"

[Files]
Source: "{#MySourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon
Name: "{usersendto}\NoCapSender"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: sendtoicon

[Run]
Filename: "netsh"; Parameters: "advfirewall firewall add rule name=""NoCapSender Local Peer Transport"" dir=in action=allow program=""{app}\{#MyAppExeName}"" enable=yes profile=private,public protocol=TCP localport=48290"; Flags: runhidden; StatusMsg: "Configuring Windows Firewall for file transfers..."; Tasks: firewallrule
Filename: "netsh"; Parameters: "advfirewall firewall add rule name=""NoCapSender Discovery UDP"" dir=in action=allow program=""{app}\{#MyAppExeName}"" enable=yes profile=private,public protocol=UDP localport=48291"; Flags: runhidden; StatusMsg: "Configuring Windows Firewall for device discovery..."; Tasks: firewallrule
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "netsh"; Parameters: "advfirewall firewall delete rule name=""NoCapSender Local Peer Transport"""; Flags: runhidden; RunOnceId: "RemoveNoCapFirewallTCP"
Filename: "netsh"; Parameters: "advfirewall firewall delete rule name=""NoCapSender Discovery UDP"""; Flags: runhidden; RunOnceId: "RemoveNoCapFirewallUDP"
