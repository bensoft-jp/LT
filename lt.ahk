#Requires AutoHotkey v2.0
#SingleInstance Force

AppName    := "lt"
AppTitle   := "Launcher and TileWindows"
AppVersion := "001.20261214"
AppAuthor  := "BenSoft"

try TraySetIcon(A_IsCompiled ? A_ScriptFullPath : A_ScriptDir "\lt.ico")

; --- 設定ファイルのパス ---
IniFile := A_ScriptDir "\lt.ini"

; グローバル変数（起動時にINIから読み込む）
CurrentHotkey := "^m"   ; 現在の起動ホットキー
GroupNames    := []     ; 用途グループ名の配列
GroupExts     := Map()  ; グループ名 -> カンマ区切り拡張子文字列
GroupItems    := Map()  ; グループ名 -> アプリ配列
CommonItems   := []     ; 共通項目配列
GroupMenus    := Map()  ; グループ名 -> 構築済み Menu オブジェクト
EmptyMenu     := Menu() ; 未選択時用メニュー

; --- 初回起動時にデフォルトのINIファイルが存在しなければ自動生成 ---
InitDefaultIni()
; --- INIファイルから設定を読み込んでメニューとホットキーを構築 ---
LoadConfigAndBuildMenus()

; =====================================================================
; ランチャーメニュー表示処理（ホットキーから呼び出し）
; =====================================================================
ShowLauncherMenu(*) {
    global TargetFiles := GetSelectedFiles()
    ; 何も選択していない、または先頭が「フォルダ（属性に "D" を含む）」の場合は共通項目のみ表示
    if (TargetFiles.Length = 0 || InStr(FileExist(TargetFiles[1]), "D")) {
        EmptyMenu.Show()
        return
    }

    SplitPath TargetFiles[1], , , &Ext
    ExtSearch := "," StrLower(Ext) ","

    MatchedGroup := ""
    for GName in GroupNames {
        if (GName = "その他")
            continue
        ExtsStr := "," StrLower(StrReplace(GroupExts[GName], " ", "")) ","
        if InStr(ExtsStr, ExtSearch) {
            MatchedGroup := GName
            break
        }
    }
    if (MatchedGroup = "" && GroupMenus.Has("その他"))
        MatchedGroup := "その他"

    if (MatchedGroup != "" && GroupMenus.Has(MatchedGroup))
        GroupMenus[MatchedGroup].Show()
    else
        EmptyMenu.Show()
}

IsExplorerOrDesktop(*) {
    return WinActive("ahk_class CabinetWClass") || WinActive("ahk_class ExploreWClass") || WinActive("ahk_class Progman") || WinActive("ahk_class WorkerW")
}

ApplyLauncherHotkey(NewHK) {
    global CurrentHotkey
    HotIf IsExplorerOrDesktop
    if (CurrentHotkey != "") {
        try Hotkey CurrentHotkey, "Off"
    }
    if (NewHK != "") {
        try {
            Hotkey NewHK, ShowLauncherMenu, "On"
            CurrentHotkey := NewHK
        } catch {
            MsgBox "ホットキーの登録に失敗しました: " NewHK "`n初期値（Ctrl+M）に戻します。"
            Hotkey "^m", ShowLauncherMenu, "On"
            CurrentHotkey := "^m"
        }
    }
    HotIf
}

; =====================================================================
; 設定ファイル（INI）の初期化・読み込み・メニュー構築
; =====================================================================

InitDefaultIni() {
    global IniFile
    if FileExist(IniFile)
        return

    IniWrite("^m", IniFile, "Main", "Hotkey")
    IniWrite("テキスト用|HTML用|画像用|その他", IniFile, "Main", "Groups")

    IniWrite("txt,log,csv,tsv,ini,inf,md,markdown,xml,json,yaml,yml,toml,conf,cfg,js,jsx,mjs,cjs,ts,tsx,css,scss,sass,less,py,pyw,pyi,ahk,ah2,bat,cmd,ps1,psm1,sh,bash,zsh,c,cpp,cc,cxx,h,hpp,cs,java,kt,kts,swift,go,rs,rb,php,pl,lua,r,sql,vue,svelte,astro,gitignore,env", IniFile, "Ext", "テキスト用")
    IniWrite("html,htm,xhtml,shtml,mht,mhtml", IniFile, "Ext", "HTML用")
    IniWrite("jpg,jpeg,png,gif,bmp,webp,ico,svg,tif,tiff,heic,avif", IniFile, "Ext", "画像用")
    IniWrite("", IniFile, "Ext", "その他")
    ; Windows標準アプリのみで構成
    IniWrite("メモ帳|notepad.exe||1", IniFile, "Items", "テキスト用")
    IniWrite("Edge|C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe||1;;---|---||1;;メモ帳|notepad.exe||1", IniFile, "Items", "HTML用")
    IniWrite("ペイント|mspaint.exe|shell32.dll|142;;プログラムから開く...|CMD_OPENWITH|shell32.dll|175", IniFile, "Items", "画像用")
    IniWrite("メモ帳|notepad.exe||1", IniFile, "Items", "その他")

    ; 共通項目（「電卓」「フォルダの作成」の2つ）
    IniWrite("電卓|calc.exe|shell32.dll|22;;フォルダの作成|CMD_NEWFOLDER|shell32.dll|4", IniFile, "Items", "COMMON")
}

LoadConfigAndBuildMenus() {
    global IniFile, CurrentHotkey, GroupNames, GroupExts, GroupItems, CommonItems, GroupMenus, EmptyMenu

    GroupNames  := []
    GroupExts   := Map()
    GroupItems  := Map()
    CommonItems := []
    GroupMenus  := Map()

    SavedHK := IniRead(IniFile, "Main", "Hotkey", "^m")
    ApplyLauncherHotkey(SavedHK != "" ? SavedHK : "^m")

    RawGroups := IniRead(IniFile, "Main", "Groups", "テキスト用|HTML用|画像用|その他")
    Loop Parse, RawGroups, "|" {
        if (A_LoopField != "")
            GroupNames.Push(A_LoopField)
    }

    for GName in GroupNames {
        GroupExts[GName]  := IniRead(IniFile, "Ext", GName, "")
        GroupItems[GName] := ParseItemLines(IniRead(IniFile, "Items", GName, ""))
    }
    CommonItems := ParseItemLines(IniRead(IniFile, "Items", "COMMON", ""))

    ; 各グループのメニューを構築（末尾に共通項目を自動追加）
    for GName in GroupNames {
        M := Menu()
        for Item in GroupItems[GName] {
            AddSingleMenuItem(M, Item, false)
        }
        if (GroupItems[GName].Length > 0 && CommonItems.Length > 0)
            M.Add()
        for Item in CommonItems {
            AddSingleMenuItem(M, Item, true)
        }
        GroupMenus[GName] := M
    }

    ; 未選択時メニュー（共通項目のみ）
    EmptyMenu := Menu()
    for Item in CommonItems {
        AddSingleMenuItem(EmptyMenu, Item, true)
    }
}

ParseItemLines(RawText) {
    Arr := []
    for Line in StrSplit(RawText, ";;") {
        if (Line = "")
            continue
        Parts := StrSplit(Line, "|")
        Label   := Parts.Length >= 1 ? Parts[1] : ""
        Path    := Parts.Length >= 2 ? Parts[2] : ""
        Icon    := Parts.Length >= 3 ? Parts[3] : ""
        IconIdx := Parts.Length >= 4 && Parts[4] != "" ? Integer(Parts[4]) : 1
        if (Label != "")
            Arr.Push({Label: Label, Path: Path, Icon: Icon, IconIdx: IconIdx})
    }
    return Arr
}

AddSingleMenuItem(MenuObj, Item, IsCommon) {
    if (Item.Label = "---") {
        MenuObj.Add()
        return
    }
    MenuObj.Add(Item.Label, (*) => ExecuteItem(Item.Path, IsCommon))
    if (Item.Icon != "") {
        try MenuObj.SetIcon(Item.Label, Item.Icon, Item.IconIdx)
    } else if (Item.Path != "" && SubStr(Item.Path, 1, 4) != "CMD_" && FileExist(Item.Path)) {
        try MenuObj.SetIcon(Item.Label, Item.Path)
    }
}

ExecuteItem(TargetPath, IsCommon) {
    global TargetFiles
    if (TargetPath = "CMD_NEWFOLDER") {
        Sleep 50
        Send "^+n"
        return
    } else if (TargetPath = "CMD_SETTINGS") {
        OpenSettingsGui()
        return
    } else if (TargetPath = "CMD_OPENWITH") {
        if (!IsSet(TargetFiles) || TargetFiles.Length = 0 || InStr(FileExist(TargetFiles[1]), "D")) {
            MsgBox "ファイルを選択した状態で実行してください。"
            return
        }
        Run 'rundll32.exe shell32.dll,OpenAs_RunDLL ' TargetFiles[1]
        return
    }
    if (IsCommon) {
        if (InStr(TargetPath, "\") && !FileExist(TargetPath)) {
            MsgBox "対象が見つかりません:`n" TargetPath
            return
        }
        Run '"' TargetPath '"'
    } else {
        OpenSelected(TargetPath)
    }
}

GetSelectedFiles() {
    Files := []
    SavedClip := ClipboardAll()
    A_Clipboard := ""
    Send "^c"
    if ClipWait(0.15) {
        Loop Parse, A_Clipboard, "`n", "`r" {
            if (A_LoopField != "" && FileExist(A_LoopField))
                Files.Push(A_LoopField)
        }
    }
    A_Clipboard := SavedClip
    return Files
}

OpenSelected(AppPath) {
    global TargetFiles
    if (InStr(AppPath, "\") && !FileExist(AppPath)) {
        MsgBox "アプリが見つかりません:`n" AppPath
        return
    }
    for FilePath in TargetFiles {
        Run '"' AppPath '" "' FilePath '"'
    }
}

; =====================================================================
; GUI設定画面（グループ・拡張子・共通項目・アプリの編集）
; =====================================================================
OpenSettingsGui() {
    global CurrentHotkey, GroupNames, GroupExts, GroupItems, CommonItems, IniFile

    ; 編集用の作業コピーを作成（キャンセル時に元データを汚さないため）
    EditGroups := GroupNames.Clone()
    EditExts   := Map()
    EditItems  := Map()
    for GName in EditGroups {
        EditExts[GName]  := GroupExts[GName]
        EditItems[GName] := CloneItemArray(GroupItems[GName])
    }
    EditItems["COMMON"] := CloneItemArray(CommonItems)
    CurrentGroup := "COMMON"

    SGui := Gui("+Owner", "ランチャー設定")
    SGui.SetFont("s9", "Yu Gothic UI")

    ; --- 最上部：起動ホットキー設定 ---
    SGui.Add("Text", "x12 y14 w95", "起動ホットキー:")
    HKCtrl := SGui.Add("Hotkey", "x110 y10 w160 h24", CurrentHotkey)
    SGui.Add("Text", "x280 y14 w400 cGray", "※入力欄をクリックして希望のキーを押してください（初期値: Ctrl+M）")

    ; --- 左ペイン：グループ一覧 ---
    SGui.Add("Text", "x12 y44 w160", "用途グループ一覧:")
    LBGroups := SGui.Add("ListBox", "x12 y64 w160 h290", BuildGroupDisplayList(EditGroups))
    LBGroups.Choose(1)

    BtnAddGrp := SGui.Add("Button", "x12 y360 w78 h26", "+ グループ追加")
    BtnDelGrp := SGui.Add("Button", "x94 y360 w78 h26", "- 削除")

    ; --- 右ペイン：選択中グループの設定 ---
    LblExt  := SGui.Add("Text", "x185 y44 w495", "対象拡張子（カンマ区切り）:")
    EditExt := SGui.Add("Edit", "x185 y64 w495 h44", "")

    SGui.Add("Text", "x185 y116 w495", "登録メニュー項目（.exeのドラッグ＆ドロップ追加も可）:")
    LVItems := SGui.Add("ListView", "x185 y136 w495 h218 Grid -Multi", ["表示名", "実行パス / コマンド", "アイコン", "番号"])
    LVItems.ModifyCol(1, 165), LVItems.ModifyCol(2, 230), LVItems.ModifyCol(3, 60), LVItems.ModifyCol(4, 35)

    ; --- 右ペイン下部：項目操作ボタン ---
    BtnAddApp := SGui.Add("Button", "x185 y360 w62 h26", "追加...")
    BtnAddUwp := SGui.Add("Button", "x251 y360 w102 h26", "ストアアプリ対応")
    BtnAddSep := SGui.Add("Button", "x357 y360 w58 h26", "区切り線")
    BtnEdtApp := SGui.Add("Button", "x419 y360 w58 h26", "編集...")
    BtnDelApp := SGui.Add("Button", "x481 y360 w52 h26", "削除")
    BtnUpApp  := SGui.Add("Button", "x537 y360 w45 h26", "↑上へ")
    BtnDnApp  := SGui.Add("Button", "x586 y360 w45 h26", "↓下へ")

    ; --- 最下部：保存・キャンセル ---
    BtnSave   := SGui.Add("Button", "x500 y402 w90 h30 Default", "保存して適用")
    BtnCancel := SGui.Add("Button", "x595 y402 w85 h30", "キャンセル")
    ; --- 内部ヘルパー（表示更新） ---
    RefreshRightPane(GKey) {
        CurrentGroup := GKey
        if (GKey = "COMMON") {
            EditExt.Value := "（すべてのメニューの末尾に自動表示されます）"
            EditExt.Opt("+ReadOnly")
            BtnDelGrp.Enabled := false
            BtnAddUwp.Enabled := false
        } else {
            EditExt.Value := EditExts[GKey]
            EditExt.Opt("-ReadOnly")
            BtnDelGrp.Enabled := (GKey != "その他")
            BtnAddUwp.Enabled := true
        }
        LVItems.Delete()
        for Item in EditItems[GKey] {
            LVItems.Add("", Item.Label, Item.Path, Item.Icon, Item.IconIdx)
        }
    }

    SaveCurrentExt() {
        if (CurrentGroup != "COMMON")
            EditExts[CurrentGroup] := Trim(EditExt.Value)
    }

    ; --- イベント登録 ---
    LBGroups.OnEvent("Change", (*) => (
        SaveCurrentExt(),
        Idx := LBGroups.Value,
        RefreshRightPane(Idx = 1 ? "COMMON" : EditGroups[Idx - 1])
    ))

    BtnAddGrp.OnEvent("Click", (*) => (
        SaveCurrentExt(),
        IB := InputBox("新しい用途グループ名を入力してください（例: 動画用）", "グループ追加", "w340 h120"),
        (IB.Result = "OK" && Trim(IB.Value) != "") ? (
            NewG := StrReplace(Trim(IB.Value), "|", ""),
            !EditExts.Has(NewG) ? (
                EditGroups.InsertAt(Max(1, EditGroups.Length), NewG),
                EditExts[NewG] := "",
                EditItems[NewG] := [],
                LBGroups.Delete(),
                LBGroups.Add(BuildGroupDisplayList(EditGroups)),
                LBGroups.Choose(EditGroups.Length),
                RefreshRightPane(NewG)
            ) : MsgBox("同じ名前のグループがすでに存在します。")
        ) : 0
    ))

    BtnDelGrp.OnEvent("Click", (*) => (
        (CurrentGroup != "COMMON" && CurrentGroup != "その他") ? (
            (MsgBox("グループ「" CurrentGroup "」を削除しますか？", "確認", "YesNo Icon?") = "Yes") ? (
                EditExts.Delete(CurrentGroup),
                EditItems.Delete(CurrentGroup),
                RemoveFromArray(EditGroups, CurrentGroup),
                LBGroups.Delete(),
                LBGroups.Add(BuildGroupDisplayList(EditGroups)),
                LBGroups.Choose(1),
                RefreshRightPane("COMMON")
            ) : 0
        ) : 0
    ))

    BtnAddApp.OnEvent("Click", (*) => (
        Res := ShowItemEditorDialog(SGui, "", "", "", 1),
        IsObject(Res) ? (
            EditItems[CurrentGroup].Push(Res),
            RefreshRightPane(CurrentGroup)
        ) : 0
    ))

    BtnAddUwp.OnEvent("Click", (*) => (
        EditItems[CurrentGroup].Push({Label: "プログラムから開く...", Path: "CMD_OPENWITH", Icon: "shell32.dll", IconIdx: 175}),
        RefreshRightPane(CurrentGroup)
    ))

    BtnAddSep.OnEvent("Click", (*) => (
        EditItems[CurrentGroup].Push({Label: "---", Path: "---", Icon: "", IconIdx: 1}),
        RefreshRightPane(CurrentGroup)
    ))

    BtnEdtApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 0 && EditItems[CurrentGroup][Row].Label != "---") ? (
            CurItem := EditItems[CurrentGroup][Row],
            Res := ShowItemEditorDialog(SGui, CurItem.Label, CurItem.Path, CurItem.Icon, CurItem.IconIdx),
            IsObject(Res) ? (
                EditItems[CurrentGroup][Row] := Res,
                RefreshRightPane(CurrentGroup),
                LVItems.Modify(Row, "Select Focus")
            ) : 0
        ) : 0
    ))
    BtnDelApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 0) ? (
            EditItems[CurrentGroup].RemoveAt(Row),
            RefreshRightPane(CurrentGroup)
        ) : 0
    ))

    BtnUpApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 1) ? (
            Tmp := EditItems[CurrentGroup][Row - 1],
            EditItems[CurrentGroup][Row - 1] := EditItems[CurrentGroup][Row],
            EditItems[CurrentGroup][Row] := Tmp,
            RefreshRightPane(CurrentGroup),
            LVItems.Modify(Row - 1, "Select Focus")
        ) : 0
    ))

    BtnDnApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 0 && Row < EditItems[CurrentGroup].Length) ? (
            Tmp := EditItems[CurrentGroup][Row + 1],
            EditItems[CurrentGroup][Row + 1] := EditItems[CurrentGroup][Row],
            EditItems[CurrentGroup][Row] := Tmp,
            RefreshRightPane(CurrentGroup),
            LVItems.Modify(Row + 1, "Select Focus")
        ) : 0
    ))

    ; .exeのドラッグ＆ドロップ追加対応
    OnDropFiles(GuiObj, GuiCtrlObj, FileArray, X, Y) {
        for FPath in FileArray {
            SplitPath FPath, , , , &NameNoExt
            EditItems[CurrentGroup].Push({Label: NameNoExt, Path: FPath, Icon: "", IconIdx: 1})
        }
        RefreshRightPane(CurrentGroup)
    }
    SGui.OnEvent("DropFiles", OnDropFiles)

    BtnSave.OnEvent("Click", (*) => (
        NewHK := HKCtrl.Value != "" ? HKCtrl.Value : "^m",
        SaveCurrentExt(),
        SaveAllConfigToIni(NewHK, EditGroups, EditExts, EditItems),
        LoadConfigAndBuildMenus(),
        SGui.Destroy()
    ))

    BtnCancel.OnEvent("Click", (*) => SGui.Destroy())
    SGui.OnEvent("Close", (*) => SGui.Destroy())

    RefreshRightPane("COMMON")
    SGui.Show("w695 h444")
}

; --- 個別項目の追加・編集サブダイアログ ---
ShowItemEditorDialog(ParentGui, DefLabel, DefPath, DefIcon, DefIdx) {
    ResultObj := ""
    DGui := Gui("+Owner" ParentGui.Hwnd, "項目の編集")
    DGui.SetFont("s9", "Yu Gothic UI")

    DGui.Add("Text", "x12 y14 w80", "表示名:")
    EdtLbl := DGui.Add("Edit", "x95 y10 w330 h24", DefLabel)

    DGui.Add("Text", "x12 y46 w80", "実行パス:")
    EdtPth := DGui.Add("Edit", "x95 y42 w275 h24", DefPath)
    BtnBrw := DGui.Add("Button", "x375 y42 w50 h24", "参照...")

    DGui.Add("Text", "x12 y78 w80", "代替アイコン:")
    EdtIco := DGui.Add("Edit", "x95 y74 w135 h24", DefIcon)
    DGui.Add("Text", "x236 y78 w32", "番号:")
    EdtIdx := DGui.Add("Edit", "x270 y74 w48 h24", DefIdx)
    BtnIco := DGui.Add("Button", "x324 y74 w101 h24", "アイコン一覧...")

    DGui.Add("Text", "x12 y104 w415 cRed", "※通常のデスクトップアプリ（.exe）専用です（ストアアプリは登録不可）")
    DGui.Add("Text", "x12 y122 w415 cGray", "※ストアアプリは設定画面の「ストアアプリ対応」ボタンから追加してください")

    BtnOk  := DGui.Add("Button", "x260 y150 w80 h26 Default", "OK")
    BtnCnl := DGui.Add("Button", "x345 y150 w80 h26", "キャンセル")

    BtnBrw.OnEvent("Click", (*) => (
        Sel := FileSelect(1, , "アプリを選択（.exe専用）", "実行ファイル (*.exe; *.bat; *.cmd)|All Files (*.*)"),
        (Sel != "") ? (
            EdtPth.Value := Sel,
            (EdtLbl.Value = "") ? (SplitPath(Sel, , , , &Nm), EdtLbl.Value := Nm) : 0
        ) : 0
    ))

    BtnIco.OnEvent("Click", (*) => (
        Picked := ShowIconPickerDialog(DGui, Trim(EdtIco.Value) != "" ? Trim(EdtIco.Value) : "shell32.dll"),
        IsObject(Picked) ? (
            EdtIco.Value := Picked.File,
            EdtIdx.Value := Picked.Idx
        ) : 0
    ))
    BtnOk.OnEvent("Click", (*) => (
        (Trim(EdtLbl.Value) != "" && Trim(EdtPth.Value) != "") ? (
            ResultObj := {
                Label: StrReplace(Trim(EdtLbl.Value), "|", ""),
                Path:  StrReplace(Trim(EdtPth.Value), "|", ""),
                Icon:  StrReplace(Trim(EdtIco.Value), "|", ""),
                IconIdx: IsInteger(EdtIdx.Value) ? Integer(EdtIdx.Value) : 1
            },
            DGui.Destroy()
        ) : MsgBox("表示名と実行パスを入力してください。")
    ))

    BtnCnl.OnEvent("Click", (*) => DGui.Destroy())
    DGui.OnEvent("Close", (*) => DGui.Destroy())

    DGui.Show("w440 h190")
    WinWaitClose(DGui.Hwnd)
    return ResultObj
}

; --- アイコン一覧選択ダイアログ（リサイズ可変・リスト選択専用） ---
ShowIconPickerDialog(ParentGui, InitFile := "shell32.dll") {
    SelectedIcon := ""
    DllList := ["shell32.dll", "imageres.dll", "ddores.dll", "moricons.dll", "wmploc.dll", "setupapi.dll"]
    IGui := Gui("+Owner" ParentGui.Hwnd " +Resize +MinSize360x280", "アイコン一覧")
    IGui.SetFont("s9", "Yu Gothic UI")

    IGui.Add("Text", "x12 y14 w65", "対象DLL:")
    CmbDll := IGui.Add("DropDownList", "x80 y10 w381", DllList)
    CmbDll.Text := InitFile
    if (CmbDll.Value = 0)
        CmbDll.Choose(1)

    LVIcons := IGui.Add("ListView", "x12 y42 w449 h310 Icon -Multi", ["番号"])

    BtnPick := IGui.Add("Button", "x295 y360 w80 h26 Default", "決定")
    BtnExit := IGui.Add("Button", "x381 y360 w80 h26", "キャンセル")

    LoadIconsToLV(TargetFile) {
        LVIcons.Delete()
        IL := IL_Create(200, 10, true)
        LVIcons.SetImageList(IL, 0)
        Idx := 1
        Loop 500 {
            Added := IL_Add(IL, TargetFile, Idx)
            if (Added = 0)
                break
            LVIcons.Add("Icon" Added, Idx)
            Idx++
        }
    }

    IGui.OnEvent("Size", (GuiObj, MinMax, W, H) => (
        (MinMax != -1) ? (
            CmbDll.Move(, , Max(120, W - 92)),
            LVIcons.Move(, , W - 24, H - 86),
            BtnPick.Move(W - 178, H - 36),
            BtnExit.Move(W - 92, H - 36)
        ) : 0
    ))

    CmbDll.OnEvent("Change", (*) => LoadIconsToLV(CmbDll.Text))

    ConfirmSelection() {
        Row := LVIcons.GetNext(0, "Focused")
        if (Row > 0) {
            SelectedIcon := {File: CmbDll.Text, Idx: Integer(LVIcons.GetText(Row, 1))}
            IGui.Destroy()
        }
    }

    LVIcons.OnEvent("DoubleClick", (*) => ConfirmSelection())
    BtnPick.OnEvent("Click", (*) => ConfirmSelection())
    BtnExit.OnEvent("Click", (*) => IGui.Destroy())
    IGui.OnEvent("Close", (*) => IGui.Destroy())

    LoadIconsToLV(CmbDll.Text)
    IGui.Show("w473 h396")
    WinWaitClose(IGui.Hwnd)
    return SelectedIcon
}

; --- バージョン・ライセンス情報ダイアログ（自作アイコン表示対応） ---
ShowAboutDialog() {
    global AppName, AppTitle, AppVersion, AppAuthor

    AGui := Gui("+Owner", AppName " について")
    AGui.SetFont("s9", "Yu Gothic UI")

    ; アイコン表示（.exe化時は自身の埋め込みアイコン、.ahk時はlt.icoを参照）
    IconSrc := A_IsCompiled ? A_ScriptFullPath : (FileExist(A_ScriptDir "\lt.ico") ? A_ScriptDir "\lt.ico" : "shell32.dll")
    IconIdx := (!A_IsCompiled && !FileExist(A_ScriptDir "\lt.ico")) ? 222 : 1
    try AGui.Add("Picture", "x20 y20 w48 h48 Icon" IconIdx, IconSrc)

    ; タイトル・バージョン・著作権
    AGui.SetFont("s11 Bold", "Yu Gothic UI")
    AGui.Add("Text", "x84 y18 w360", AppName " - " AppTitle)

    AGui.SetFont("s9 Norm", "Yu Gothic UI")
    AGui.Add("Text", "x84 y42 w360", "Version " AppVersion "`nCopyright (c) 2026 " AppAuthor)

    ; 区切り線とライセンス表記
    AGui.Add("Text", "x20 y84 w420 0x10") ; 水平線
    AGui.Add("Text", "x20 y96 w420", "【ライセンス情報】`n"
        . "本ソフトウェアは AutoHotkey v2.0 (GNU General Public License v2.0) を使用して開発されています。`n"
        . "本ソフトウェアおよび同梱のソースコードも GPL v2 に基づき公開・配布されます(無保証)。")

    BtnOk := AGui.Add("Button", "x360 y164 w80 h26 Default", "OK")
    BtnOk.OnEvent("Click", (*) => AGui.Destroy())
    AGui.OnEvent("Close", (*) => AGui.Destroy())

    AGui.Show("w460 h202")
}

; --- 設定画面用の補助・INI書き出し関数 ---
BuildGroupDisplayList(GroupsArr) {
    List := ["★ 共通項目"]
    for G in GroupsArr
        List.Push(G)
    return List
}

CloneItemArray(Arr) {
    NewArr := []
    for Item in Arr
        NewArr.Push({Label: Item.Label, Path: Item.Path, Icon: Item.Icon, IconIdx: Item.IconIdx})
    return NewArr
}

RemoveFromArray(Arr, Val) {
    Loop Arr.Length {
        if (Arr[A_Index] = Val) {
            Arr.RemoveAt(A_Index)
            return
        }
    }
}

SaveAllConfigToIni(HotkeyStr, GroupsArr, ExtsMap, ItemsMap) {
    global IniFile
    if FileExist(IniFile)
        FileDelete(IniFile)

    IniWrite(HotkeyStr, IniFile, "Main", "Hotkey")

    GStr := ""
    for G in GroupsArr
        GStr .= (GStr = "" ? "" : "|") G
    IniWrite(GStr, IniFile, "Main", "Groups")

    for G in GroupsArr {
        IniWrite(ExtsMap[G], IniFile, "Ext", G)
        IniWrite(SerializeItemLines(ItemsMap[G]), IniFile, "Items", G)
    }
    IniWrite(SerializeItemLines(ItemsMap["COMMON"]), IniFile, "Items", "COMMON")
}

SerializeItemLines(Arr) {
    Out := ""
    for Item in Arr {
        Line := Item.Label "|" Item.Path "|" Item.Icon "|" Item.IconIdx
        Out .= (Out = "" ? "" : ";;") Line
    }
    return Out
}

; =====================================================================
; タスクトレイアイコンをクリックして Windows 7 風ウィンドウ縦横整列
; =====================================================================
Tray := A_TrayMenu
Tray.Delete()

Tray.Add("重ねて表示",         (*) => ArrangeWindows("cascade"))
Tray.Add("上下に並べて表示",   (*) => ArrangeWindows("horizontal"))
Tray.Add("左右に並べて表示",   (*) => ArrangeWindows("vertical"))
Tray.Add()
Tray.Add("デスクトップの表示", (*) => ComObject("Shell.Application").ToggleDesktop())
Tray.Add()
Tray.Add("ランチャー設定...",  (*) => OpenSettingsGui())
Tray.Add("lt について...",     (*) => ShowAboutDialog())
Tray.Add("再起動",             (*) => Reload())
Tray.Add("終了",               (*) => ExitApp())

Tray.ClickCount := 1
OnMessage(0x404, TrayIconClick)

TrayIconClick(wParam, lParam, msg, hwnd) {
    if (lParam = 0x202) {
        Tray.Show()
        return 0
    }
}

; --- 単純縦横整列（左右＝常に横一列、上下＝常に縦一列） ---
ArrangeWindows(Mode) {
    MonitorGetWorkArea(MonitorGetPrimary(), &WorkL, &WorkT, &WorkR, &WorkB)
    WorkW := WorkR - WorkL
    WorkH := WorkB - WorkT

    TargetWins := []
    for WinID in WinGetList() {
        try {
            MinMax := WinGetMinMax(WinID)
            if (MinMax = -1)
                continue

            Cloaked := 0
            DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", WinID, "Int", 14, "Int*", &Cloaked, "Int", 4)
            if (Cloaked != 0)
                continue

            Title   := WinGetTitle(WinID)
            Class   := WinGetClass(WinID)
            Style   := WinGetStyle(WinID)
            ExStyle := WinGetExStyle(WinID)

            if (Title = "" || Class = "Progman" || Class = "WorkerW" || Class = "Shell_TrayWnd" || Class = "Shell_SecondaryTrayWnd" || Class = "Windows.UI.Core.CoreWindow")
                continue
            if (ExStyle & 0x80)
                continue
            if !(Style & 0x10000)
                continue

            if (MinMax = 1) {
                WinRestore(WinID)
                Sleep 30
            }

            TargetWins.Push(WinID)
        }
    }

    Count := TargetWins.Length
    if (Count = 0)
        return

    Pad := 7

    Loop Count {
        WinID := TargetWins[A_Index]
        idx := A_Index - 1

        if (Mode = "vertical") {
            ; 左右に並べて表示（常に横一列に等分）
            w := Floor(WorkW / Count)
            x := WorkL + (w * idx)
            WinMove(x - Pad, WorkT, w + (Pad * 2), WorkH + Pad, WinID)
        } else if (Mode = "horizontal") {
            ; 上下に並べて表示（常に縦一列に等分）
            h := Floor(WorkH / Count)
            y := WorkT + (h * idx)
            WinMove(WorkL - Pad, y, WorkW + (Pad * 2), h + Pad, WinID)
        } else if (Mode = "cascade") {
            ; 重ねて表示
            Offset := idx * 30
            w := Floor(WorkW * 0.75)
            h := Floor(WorkH * 0.75)
            WinMove(WorkL + Offset, WorkT + Offset, w, h, WinID)
        }
    }
}
