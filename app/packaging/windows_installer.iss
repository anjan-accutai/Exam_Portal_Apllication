; Inno Setup 6+ script to package the Flutter Windows Release folder into one shareable Setup.exe
; Prerequisites:
;   1. Install Inno Setup 6+ (https://jrsoftware.org/isinfo.php)
;   2. Run: flutter build windows --release
;   3. Compile this script in Inno Setup Compiler -> produces dist\AccutaiExamPortal_Setup.exe

[Setup]
AppName=Accutai Exam Portal
AppVersion=1.0.0
AppPublisher=Accutai
DefaultDirName={autopf}\Accutai Exam Portal
DefaultGroupName=Accutai Exam Portal
OutputDir=..\dist
OutputBaseFilename=AccutaiExamPortal_Setup
SetupIconFile=accutai.ico
Compression=lzma
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Accutai Exam Portal"; Filename: "{app}\accutai_exam_portal.exe"; IconFilename: "{app}\accutai_exam_portal.exe"
Name: "{autodesktop}\Accutai Exam Portal"; Filename: "{app}\accutai_exam_portal.exe"; IconFilename: "{app}\accutai_exam_portal.exe"

[Run]
Filename: "{app}\accutai_exam_portal.exe"; Description: "Launch Accutai Exam Portal"; Flags: nowait postinstall skipifsilent
