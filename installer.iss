; =====================================================================
;  NetIPSwitch - Inno Setup 6 install script
;  Build with build.ps1 (passes /DWiresharkInstaller=<file name>).
;  This file MUST be saved as UTF-8 with BOM so ISCC reads Chinese correctly.
;  Target: Inno Setup 6 (Unicode). Verified against 6.7.4 message set.
; =====================================================================

; Wireshark installer file name expected next to setup.exe ({src}).
; build.ps1 overrides this via /DWiresharkInstaller=...
#ifndef WiresharkInstaller
  #define WiresharkInstaller "Wireshark-4.6.10-x64.exe"
#endif

#define MyAppName      "NetIPSwitch"
#define MyAppVersion   "1.0.0"
#define MyAppPublisher "Internal Engineering Tool"

[Setup]
; Fixed AppId -> same AppId enables in-place overwrite upgrade.
AppId={{450F1F7D-7186-4F59-85C8-72606F6AFC04}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\NetIPSwitch
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
; x64 engineer machines (Win10/11). Install in 64-bit mode so {pf} = Program Files.
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=dist
OutputBaseFilename=NetIPSwitch-Setup-{#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no
UninstallDisplayIcon={sys}\netshell.dll,0
UninstallDisplayName={#MyAppName}
VersionInfoVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Setup
VersionInfoProductName={#MyAppName}
; Internal use, unsigned. SmartScreen steps are documented in README.txt.
CloseApplications=no
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "ChineseSimplified.isl"

[Files]
; Program files (always refreshed on upgrade).
Source: "NetIPSwitch.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "NetIPSwitch.bat"; DestDir: "{app}"; Flags: ignoreversion
Source: "NetIPSwitch.vbs"; DestDir: "{app}"; Flags: ignoreversion
Source: "README.txt";      DestDir: "{app}"; Flags: ignoreversion
; User data: seed defaults on first install only; keep on upgrade; keep on uninstall.
Source: "config.json";  DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "presets.json"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall

[Icons]
; Desktop shortcut launches the hidden VBS wrapper (no console flash before UAC).
Name: "{autodesktop}\NetIPSwitch"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\NetIPSwitch.vbs"""; WorkingDir: "{app}"; IconFilename: "{sys}\netshell.dll"; IconIndex: 0; Comment: "倍福控制器 IP 扫描 / 修改工具"

[Run]
; Optional: launch the Wireshark installer sitting next to setup.exe.
; Shown only when Wireshark/Npcap is missing AND the installer file exists.
Filename: "{src}\{#WiresharkInstaller}"; Description: "立即安装 Wireshark（含被动嗅探所需的 Npcap 驱动）"; Flags: postinstall skipifsilent shellexec unchecked; Check: WiresharkMissingAndInstallerAvailable

[Code]
const
  WiresharkInstallerFile = '{#WiresharkInstaller}';

// Locate tshark.exe in common install locations (mirrors the script's fallback).
function FindTsharkPath(): string;
var
  I: Integer;
  Drives: string;
  P: string;
begin
  Result := '';
  P := ExpandConstant('{pf}\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  P := ExpandConstant('{pf32}\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  P := ExpandConstant('{localappdata}\Programs\Wireshark\tshark.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  // Field laptops often install Wireshark on a non-system drive.
  Drives := 'CDEFGHIJKLMNOPQRSTUVWXYZ';
  for I := 1 to Length(Drives) do begin
    P := Copy(Drives, I, 1) + ':\Program Files\Wireshark\tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
    P := Copy(Drives, I, 1) + ':\Program Files (x86)\Wireshark\tshark.exe';
    if FileExists(P) then begin Result := P; Exit; end;
  end;
end;

// Npcap driver presence: service key, driver file, or its wpcap.dll.
function NpcapInstalled(): Boolean;
begin
  Result :=
    RegKeyExists(HKLM, 'SYSTEM\CurrentControlSet\Services\npcap') or
    FileExists(ExpandConstant('{sys}\drivers\npcap.sys')) or
    FileExists(ExpandConstant('{sys}\Npcap\wpcap.dll'));
end;

function WiresharkReady(): Boolean;
begin
  Result := (FindTsharkPath() <> '') and NpcapInstalled();
end;

// Gate for the postinstall checkbox: missing dependency AND installer available.
function WiresharkMissingAndInstallerAvailable(): Boolean;
begin
  Result := (not WiresharkReady()) and
            FileExists(ExpandConstant('{src}\' + WiresharkInstallerFile));
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then begin
    if WiresharkReady() then
      WizardForm.FinishedLabel.Caption :=
        'NetIPSwitch installation complete.' + #13#10#13#10 +
        'Detected Wireshark (tshark) and the Npcap driver; sniffing discovery is ready to use.'
    else
      WizardForm.FinishedLabel.Caption :=
        'NetIPSwitch installation complete.' + #13#10#13#10 +
        'Wireshark / Npcap driver not detected; sniffing discovery is temporarily unavailable ' +
        '(ARP/Ping scan still works).' + #13#10 +
        'Run the Wireshark Windows x64 installer in the same folder as this setup, ' +
        'and check "Install Npcap" during its installation.' + #13#10 +
        'If that installer is not beside this setup, download it from https://www.wireshark.org/download.html.';
  end;
end;