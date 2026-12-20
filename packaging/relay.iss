[Setup]
AppId=dev.relaydrop.relay
AppName=Relay
AppVersion=0.1.0
AppPublisher=Relay contributors
AppPublisherURL=https://github.com/Shahal806/relay
DefaultDirName={localappdata}\Programs\Relay
DefaultGroupName=Relay
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=Relay-0.1.0-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\relay.exe
LicenseFile=..\LICENSE

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\Relay"; Filename: "{app}\relay.exe"
[Run]
Filename: "{app}\relay.exe"; Description: "Open Relay"; Flags: postinstall nowait skipifsilent
