; Installer for the Domikosha POS cash register (kiosk build).
; Build:  powershell -File installer\build_installer.ps1
; Output: build\installer\DomikoshaPOS-Setup-<version>.exe

; /DTest = test build: installs next to production (own id, folder, name).
#ifdef Test
  #define AppName "Domikosha POS ТЕСТ"
  #define AppIdGuid "6F1B8E52-3C1D-4E7A-9B0A-D0A1C0FFEE02"
  #define FilePrefix "DomikoshaPOS-TEST-Setup-"
#else
  #define AppName "Domikosha POS"
  #define AppIdGuid "6F1B8E52-3C1D-4E7A-9B0A-D0A1C0FFEE01"
  #define FilePrefix "DomikoshaPOS-Setup-"
#endif
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppExe "pos_desktop.exe"
#define Release "..\build\windows\x64\runner\Release"

[Setup]
; Fixed id: a newer installer upgrades the existing install in place.
AppId={{{#AppIdGuid}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Domikosha
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename={#FilePrefix}{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Close a running cash register before replacing its files.
CloseApplications=force
RestartApplications=no

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
#ifndef Test
Name: "autostart"; Description: "Запускать кассу автоматически при входе в Windows"; GroupDescription: "Режим киоска:"
#endif
Name: "desktopicon"; Description: "Ярлык на рабочем столе"; GroupDescription: "Ярлыки:"

[Files]
; build_installer.ps1 copies the x64 Visual C++ runtime (msvcp140,
; vcruntime140, vcruntime140_1) into Release first - app-local, so the target
; PC needs no separate redistributable.
Source: "{#Release}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Удалить {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon
#ifndef Test
Name: "{commonstartup}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: autostart
#endif

[Run]
Filename: "{app}\{#AppExe}"; Description: "Запустить кассу"; Flags: nowait postinstall skipifsilent

; Local data (offline queue, cached logins) lives in the user's AppData and is
; deliberately NOT removed on uninstall - it may hold sales not yet synced.
