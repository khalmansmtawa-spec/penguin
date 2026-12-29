#ifndef MyVersion
  #define MyVersion "1.0.0"
#endif

[Setup]
AppName=PENGUIN
AppVersion={#MyVersion}
CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll
PrivilegesRequired=lowest
UsePreviousAppDir=yes
RestartApplications=no
DefaultDirName={localappdata}\PENGUIN
DefaultGroupName=PENGUIN
PrivilegesRequiredOverridesAllowed=commandline dialog
OutputDir=..\dist
OutputBaseFilename=PENGUIN-Setup
SetupIconFile=penguin.ico
UninstallDisplayIcon={app}\penguin.ico
ChangesAssociations=yes
Compression=lzma
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "penguin.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\PENGUIN"; Filename: "{app}\transfer.exe"; IconFilename: "{app}\penguin.ico"
Name: "{autodesktop}\PENGUIN"; Filename: "{app}\transfer.exe"; IconFilename: "{app}\penguin.ico"
[Run]
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden skipifdoesntexist
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""PENGUIN"""; Flags: runhidden; Check: IsAdminInstallMode
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""PENGUIN"" dir=in action=allow program=""{app}\transfer.exe"" enable=yes profile=any"; Flags: runhidden; Check: IsAdminInstallMode
Filename: "{app}\transfer.exe"; Description: "Fungua PENGUIN"; Flags: nowait postinstall skipifsilent runasoriginaluser
Filename: "{app}\transfer.exe"; Flags: nowait runasoriginaluser; Check: WizardSilent

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""PENGUIN"""; Flags: runhidden; Check: IsAdminInstallMode
