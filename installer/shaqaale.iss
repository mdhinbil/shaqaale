; Shaqaale for Windows — Inno Setup script. Built in CI:
;   ISCC /DAppVersion=1.0.N /DSrcDir=<flutter Release folder> installer\shaqaale.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SrcDir
  #define SrcDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{DECE1294-F564-4CE0-962F-9B0A317DC380}
AppName=Shaqaale
AppVersion={#AppVersion}
AppPublisher=MareegTech Solutions
AppPublisherURL=https://mareegtech.com
DefaultDirName={autopf}\Shaqaale
DefaultGroupName=Shaqaale
DisableProgramGroupPage=yes
OutputDir=..\out
OutputBaseFilename=Shaqaale-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\shaqaale.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequiredOverridesAllowed=dialog
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SrcDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Shaqaale"; Filename: "{app}\shaqaale.exe"
Name: "{group}\Uninstall Shaqaale"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Shaqaale"; Filename: "{app}\shaqaale.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\shaqaale.exe"; Description: "{cm:LaunchProgram,Shaqaale}"; Flags: nowait postinstall skipifsilent
