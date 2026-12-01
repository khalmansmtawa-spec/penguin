[Setup]
AppName=PENGUIN
AppVersion=0.5.0
DefaultDirName={autopf}\PENGUIN
DefaultGroupName=PENGUIN
OutputDir=..\dist
OutputBaseFilename=PENGUIN-Setup
Compression=lzma
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\PENGUIN"; Filename: "{app}\transfer.exe"
Name: "{autodesktop}\PENGUIN"; Filename: "{app}\transfer.exe"
[Run]
Filename: "{app}\transfer.exe"; Description: "Fungua PENGUIN"; Flags: nowait postinstall skipifsilent
