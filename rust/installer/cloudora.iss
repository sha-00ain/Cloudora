; Inno Setup script. Built in CI: iscc /DAppDir=<folder with cloudora.exe + tdjson.dll> /DOutDir=<dir>
#ifndef AppDir
  #define AppDir "..\dist\Cloudora-rust-windows-x64"
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppName=Cloudora
AppVersion=0.2.0
AppPublisher=Cloudora
DefaultDirName={autopf}\Cloudora
DefaultGroupName=Cloudora
OutputDir={#OutDir}
OutputBaseFilename=Cloudora-Setup
Compression=lzma2/max
SolidCompression=yes
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\cloudora.exe

[Files]
Source: "{#AppDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{group}\Cloudora"; Filename: "{app}\cloudora.exe"
Name: "{autodesktop}\Cloudora"; Filename: "{app}\cloudora.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Run]
Filename: "{app}\cloudora.exe"; Description: "Start Cloudora"; Flags: nowait postinstall skipifsilent
