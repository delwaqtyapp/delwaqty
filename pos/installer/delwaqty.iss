; Delwaqty Cashier installer (also used by the in-app update)
; Single shop build (DelwaqtyShopPos): net8.0-windows self-contained (Windows 10+).
; Windows 7 / net48 is retired (owner decision, Nov 28 2026).
;
; Build (Inno Setup 6):
;   iscc /DSourceDir=publish\shop-net8 /DOutputBase=delwaqty-cashier-setup-net8-b1 pos\installer\delwaqty.iss

; Path macros (SourceDir, OutputDir) are resolved
; RELATIVE TO THIS SCRIPT'S DIRECTORY when passed relative - callers must
; pass ABSOLUTE paths (the CI workflow does, from $PWD). The defaults below
; are for local experiments only and follow the same rule.
#ifndef SourceDir
  #define SourceDir "publish\shop-net8"
#endif
#ifndef OutputBase
  #define OutputBase "delwaqty-cashier-setup-local"
#endif
#ifndef OutputDir
  #define OutputDir "installer-output"
#endif
#define AppVersion "1.0.0"

[Setup]
; Fixed once: never change, or upgrades stop detecting the installed app.
AppId={{2AB17727-0344-429A-A483-09C214E72080}
AppName=دلوقتي كاشير (Delwaqty Cashier)
SetupIconFile=..\Delwaqty.Pos.Wpf\Assets\delwaqty.ico
UninstallDisplayIcon={app}\DelwaqtyShopPos.exe
AppVersion={#AppVersion}
AppPublisher=Delwaqty
DefaultDirName={autopf}\DelwaqtyPos
DefaultGroupName=دلوقتي كاشير
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBase}
; Per-machine install (NOT per-user): every Windows user on the shop PC runs
; the same app and the same data dir - per-user installs scatter the SQLite
; DB and break multi-shift shops.
PrivilegesRequired=admin
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
; Signing: unsigned builds trigger SmartScreen - see the launch-blocker note
; in pos/docs/installer-and-autoupdate.md (design notes; OTA is not shipped).

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop shortcut"; GroupDescription: "Shortcuts:"

[Dirs]
; The data dir C:\ProgramData\DelwaqtyPos is deliberately NOT pre-created here.
; The app creates it as the running Windows user and then locks it down to
; SYSTEM + Administrators + that user (DataDirSecurity.Harden). Pre-creating it
; with everyone-modify would give every local user read/write on shop data.

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[InstallDelete]
; #378: remove existing shortcuts before the new ones are written, so an upgrade
; never leaves duplicates. If a shortcut is ever RENAMED, keep the old name here (old English names: Delwaqty POS).
Type: filesandordirs; Name: "{commonprograms}\Delwaqty POS"
Type: files; Name: "{commondesktop}\Delwaqty POS.lnk"
Type: files; Name: "{group}\دلوقتي كاشير.lnk"
Type: files; Name: "{commondesktop}\دلوقتي كاشير.lnk"

[Icons]
Name: "{group}\دلوقتي كاشير"; Filename: "{app}\DelwaqtyShopPos.exe"; IconFilename: "{app}\DelwaqtyShopPos.exe"
Name: "{commondesktop}\دلوقتي كاشير"; Filename: "{app}\DelwaqtyShopPos.exe"; IconFilename: "{app}\DelwaqtyShopPos.exe"; Tasks: desktopicon

[Run]
; No skipifsilent: the OTA handoff runs the installer with /VERYSILENT and the
; app has already exited, so this entry is what brings the cashier back up
; after a silent in-app update. It still runs only after a successful install.
Filename: "{app}\DelwaqtyShopPos.exe"; Description: "Run Delwaqty Cashier"; Flags: nowait postinstall runasoriginaluser

