#Requires AutoHotkey v2.0
#SingleInstance Force

AppName    := "LT"
AppTitle   := "Launcher and TileWindows"
AppVersion := "002.20261214"
AppAuthor  := "BenSoft"

try {
    TraySetIcon(A_IsCompiled ? A_ScriptFullPath : A_ScriptDir "\lt.ico")
} catch {
}
A_IconTip := AppName " ver. " SubStr(AppVersion, 1, 3)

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

; トレイランチャー用グローバル変数
TL_ClickMode       := "Left" ; "Left" = 左クリックでランチャー / "Right" = 右クリックでランチャー
TL_Nodes           := []     ; ツリーノード配列 {Id, ParentId, Type, Label, Path, Icon, IconIdx, Expand}
TL_Menu            := Menu() ; 構築済みトレイランチャーメニュー
TL_PendingSubMenus := Map()  ; 未展開Menu.Handle -> {Type, Path, GName}
TL_ExtIconCache    := Map()  ; ".html" -> {File, Idx}

; --- 初回起動時にデフォルトのINIファイルが存在しなければ自動生成 ---
InitDefaultIni()
; --- INIファイルから設定を読み込んでメニューとホットキーを構築 ---
LoadConfigAndBuildMenus()
TL_InitAndLoad()

; =====================================================================
; ランチャーメニュー表示処理（ホットキーから呼び出し）
; =====================================================================
ShowLauncherMenu(*) {
    global TargetFiles := GetSelectedFiles()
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
        try {
            Hotkey CurrentHotkey, "Off"
        } catch {
        }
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

    IniWrite("メモ帳|notepad.exe||1", IniFile, "Items", "テキスト用")
    IniWrite("Edge|C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe||1;;---|---||1;;メモ帳|notepad.exe||1", IniFile, "Items", "HTML用")
    IniWrite("ペイント|mspaint.exe|shell32.dll|142;;プログラムから開く...|CMD_OPENWITH|shell32.dll|175", IniFile, "Items", "画像用")
    IniWrite("メモ帳|notepad.exe||1", IniFile, "Items", "その他")
    IniWrite("", IniFile, "Items", "COMMON")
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

    EmptyMenu := Menu()
    AddSingleMenuItem(EmptyMenu, {Label: "フォルダの作成",             Path: "CMD_NEWFOLDER", Icon: "shell32.dll", IconIdx: 4},  true)
    AddSingleMenuItem(EmptyMenu, {Label: "新規テキストファイルの作成", Path: "CMD_NEWTXT",    Icon: "shell32.dll", IconIdx: 71}, true)
    AddSingleMenuItem(EmptyMenu, {Label: "ここでターミナルを開く",     Path: "CMD_TERMINAL",  Icon: "imageres.dll", IconIdx: 263}, true)
    if (CommonItems.Length > 0)
        EmptyMenu.Add()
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
        try {
            MenuObj.SetIcon(Item.Label, Item.Icon, Item.IconIdx)
        } catch {
        }
    } else if (Item.Path != "" && SubStr(Item.Path, 1, 4) != "CMD_" && FileExist(Item.Path)) {
        try {
            MenuObj.SetIcon(Item.Label, Item.Path)
        } catch {
        }
    }
}

ExecuteItem(TargetPath, IsCommon) {
    global TargetFiles
    if (TargetPath = "CMD_NEWFOLDER") {
        Sleep 50
        Send "^+n"
        return
    } else if (TargetPath = "CMD_NEWTXT") {
        Dir := GetCurrentExplorerDir()
        if (Dir != "" && DirExist(Dir)) {
            Base := Dir "\新規テキスト ドキュメント"
            NewFile := Base ".txt"
            Idx := 2
            while FileExist(NewFile) {
                NewFile := Base " (" Idx ").txt"
                Idx++
            }
            try {
                FileAppend("", NewFile, "UTF-8-RAW")
            } catch {
                MsgBox "テキストファイルの作成に失敗しました。"
            }
        }
        return
    } else if (TargetPath = "CMD_TERMINAL") {
        Dir := GetCurrentExplorerDir()
        if (Dir = "" || !DirExist(Dir))
            Dir := A_Desktop
        if FileExist(EnvGet("LOCALAPPDATA") "\Microsoft\WindowsApps\wt.exe")

            Run 'wt.exe -d "' Dir '"'
        else
            Run 'cmd.exe /k cd /d "' Dir '"'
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

GetCurrentExplorerDir() {
    hwnd := WinActive("A")
    if (!hwnd)
        return A_Desktop
    cls := WinGetClass(hwnd)
    if (cls = "Progman" || cls = "WorkerW")
        return A_Desktop
    if (cls = "CabinetWClass" || cls = "ExploreWClass") {
        try {
            for win in ComObject("Shell.Application").Windows {
                if (win.HWND = hwnd)
                    return win.Document.Folder.Self.Path
            }
        } catch {
        }
    }
    return A_Desktop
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
; GUI設定画面（タブ1：拡張子別ランチャー / タブ2：トレイランチャー）
; =====================================================================
OpenSettingsGui() {
    global CurrentHotkey, GroupNames, GroupExts, GroupItems, CommonItems, IniFile
    global TL_ClickMode, TL_Nodes

    EditGroups := GroupNames.Clone()
    EditExts   := Map()
    EditItems  := Map()
    for GName in EditGroups {
        EditExts[GName]  := GroupExts[GName]
        EditItems[GName] := CloneItemArray(GroupItems[GName])
    }
    EditItems["COMMON"] := CloneItemArray(CommonItems)
    CurrentGroup := "COMMON"

    EditTLNodes := TL_CloneNodes(TL_Nodes)

    SGui := Gui("+Owner", "ランチャー設定")
    SGui.SetFont("s9", "Yu Gothic UI")

    Tabs := SGui.Add("Tab3", "x8 y8 w696 h426", ["拡張子別ランチャー", "トレイランチャー"])

    ; =================================================================
    ; 【タブ 1】拡張子別ランチャー（既存機能そのまま）
    ; =================================================================
    Tabs.UseTab(1)

    SGui.Add("Text", "x20 y44 w95", "起動ホットキー:")
    HKCtrl := SGui.Add("Hotkey", "x118 y40 w160 h24", CurrentHotkey)
    SGui.Add("Text", "x288 y44 w400 cGray", "※入力欄をクリックして希望のキーを押してください（初期値: Ctrl+M）")

    SGui.Add("Text", "x20 y74 w160", "用途グループ一覧:")
    LBGroups := SGui.Add("ListBox", "x20 y94 w160 h290", BuildGroupDisplayList(EditGroups))
    LBGroups.Choose(1)

    BtnAddGrp := SGui.Add("Button", "x20 y390 w78 h26", "+ グループ追加")
    BtnDelGrp := SGui.Add("Button", "x102 y390 w78 h26", "- 削除")

    LblExt  := SGui.Add("Text", "x193 y74 w495", "対象拡張子（カンマ区切り）:")
    EditExt := SGui.Add("Edit", "x193 y94 w495 h44", "")

    SGui.Add("Text", "x193 y146 w495", "登録メニュー項目（.exeのドラッグ＆ドロップ追加も可）:")
    LVItems := SGui.Add("ListView", "x193 y166 w495 h218 Grid -Multi", ["表示名", "実行パス / コマンド", "アイコン", "番号"])
    LVItems.ModifyCol(1, 165), LVItems.ModifyCol(2, 230), LVItems.ModifyCol(3, 60), LVItems.ModifyCol(4, 35)

    BtnAddApp := SGui.Add("Button", "x193 y390 w62 h26", "追加...")
    BtnAddUwp := SGui.Add("Button", "x259 y390 w102 h26", "ストアアプリ対応")
    BtnAddSep := SGui.Add("Button", "x365 y390 w58 h26", "区切り線")
    BtnEdtApp := SGui.Add("Button", "x427 y390 w58 h26", "編集...")
    BtnDelApp := SGui.Add("Button", "x489 y390 w52 h26", "削除")
    BtnUpApp  := SGui.Add("Button", "x545 y390 w45 h26", "↑上へ")
    BtnDnApp  := SGui.Add("Button", "x594 y390 w45 h26", "↓下へ")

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
        IsObject(Res) ? (EditItems[CurrentGroup].Push(Res), RefreshRightPane(CurrentGroup)) : 0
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
            IsObject(Res) ? (EditItems[CurrentGroup][Row] := Res, RefreshRightPane(CurrentGroup), LVItems.Modify(Row, "Select Focus")) : 0
        ) : 0
    ))

    BtnDelApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 0) ? (EditItems[CurrentGroup].RemoveAt(Row), RefreshRightPane(CurrentGroup)) : 0
    ))

    BtnUpApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 1) ? (
            Tmp := EditItems[CurrentGroup][Row - 1], EditItems[CurrentGroup][Row - 1] := EditItems[CurrentGroup][Row], EditItems[CurrentGroup][Row] := Tmp,
            RefreshRightPane(CurrentGroup), LVItems.Modify(Row - 1, "Select Focus")
        ) : 0
    ))

    BtnDnApp.OnEvent("Click", (*) => (
        Row := LVItems.GetNext(0, "Focused"),
        (Row > 0 && Row < EditItems[CurrentGroup].Length) ? (
            Tmp := EditItems[CurrentGroup][Row + 1], EditItems[CurrentGroup][Row + 1] := EditItems[CurrentGroup][Row], EditItems[CurrentGroup][Row] := Tmp,
            RefreshRightPane(CurrentGroup), LVItems.Modify(Row + 1, "Select Focus")
        ) : 0
    ))

    ; =================================================================
    ; 【タブ 2】トレイランチャー（新規追加：ツリー構造・UWP・フォルダ展開）
    ; =================================================================
    Tabs.UseTab(2)

    SGui.Add("Text", "x20 y44 w125", "トレイアイコン操作:")
    RadLeft  := SGui.Add("Radio", "x150 y42 w250", "左クリック: ランチャー / 右クリック: 整列・設定")
    RadRight := SGui.Add("Radio", "x405 y42 w275", "右クリック: ランチャー / 左クリック: 整列・設定")
    if (TL_ClickMode = "Right")
        RadRight.Value := 1
    else
        RadLeft.Value := 1

    SGui.Add("Text", "x20 y72 w660", "メニュー構成ツリー（サブメニュー選択中に追加するとその階層に入ります / .exe・フォルダのD&&D可）:")
    TV := SGui.Add("TreeView", "x20 y92 w668 h288")

    BtnTLSub  := SGui.Add("Button", "x20 y388 w95 h26", "+ サブメニュー")
    BtnTLApp  := SGui.Add("Button", "x120 y388 w75 h26", "アプリ追加...")
    BtnTLUwp  := SGui.Add("Button", "x200 y388 w95 h26", "ストアアプリ...")
    BtnTLFld  := SGui.Add("Button", "x300 y388 w85 h26", "フォルダ追加...")
    BtnTLSep  := SGui.Add("Button", "x390 y388 w62 h26", "区切り線")
    BtnTLEdt  := SGui.Add("Button", "x457 y388 w58 h26", "編集...")
    BtnTLDel  := SGui.Add("Button", "x520 y388 w52 h26", "削除")
    BtnTLUp   := SGui.Add("Button", "x577 y388 w50 h26", "↑上へ")
    BtnTLDn   := SGui.Add("Button", "x632 y388 w56 h26", "↓下へ")

    TvIdToNodeId := Map()
    NodeIdToTvId := Map()

    TL_BuildTreeView(SelectNodeId := 0) {
        TV.Delete()
        TvIdToNodeId := Map()
        NodeIdToTvId := Map()
        TL_InsertTreeChildren(0, 0)
        if (SelectNodeId > 0 && NodeIdToTvId.Has(SelectNodeId))
            TV.Modify(NodeIdToTvId[SelectNodeId], "Select Vis")
    }

    TL_InsertTreeChildren(ParentNodeId, ParentTvId) {
        for Node in EditTLNodes {
            if (Node.ParentId != ParentNodeId)
                continue
            Disp := Node.Label
            if (Node.Type = "SubMenu")
                Disp := "📁 [メニュー] " Node.Label
            else if (Node.Type = "Folder")
                Disp := "📂 " Node.Label (Node.Expand ? " [展開する]" : " [開く]")
            else if (Node.Type = "UWP")
                Disp := "🟦 " Node.Label
            else if (Node.Type = "Sep")
                Disp := "──────────"
            tvId := TV.Add(Disp, ParentTvId, "Expand")
            TvIdToNodeId[tvId] := Node.Id
            NodeIdToTvId[Node.Id] := tvId
            if (Node.Type = "SubMenu")
                TL_InsertTreeChildren(Node.Id, tvId)
        }
    }

    TL_GetTargetParentId() {
        selTv := TV.GetSelection()
        if (!selTv || !TvIdToNodeId.Has(selTv))
            return 0
        nId := TvIdToNodeId[selTv]
        Node := TL_FindNodeById(EditTLNodes, nId)
        return IsObject(Node) ? (Node.Type = "SubMenu" ? Node.Id : Node.ParentId) : 0
    }

    TL_BuildTreeView()
    TL_BindTab2Events(SGui, TV, EditTLNodes, &TvIdToNodeId, TL_BuildTreeView, TL_GetTargetParentId, BtnTLSub, BtnTLApp, BtnTLUwp, BtnTLFld, BtnTLSep, BtnTLEdt, BtnTLDel, BtnTLUp, BtnTLDn)

    ; =================================================================
    ; タブ共通：ドラッグ＆ドロップ・保存・キャンセル
    ; =================================================================
    Tabs.UseTab()

    BtnSave   := SGui.Add("Button", "x510 y442 w95 h30 Default", "保存して適用")
    BtnCancel := SGui.Add("Button", "x610 y442 w90 h30", "キャンセル")

    OnDropFiles(GuiObj, GuiCtrlObj, FileArray, X, Y) {
        if (Tabs.Value = 1) {
            for FPath in FileArray {
                SplitPath FPath, , , , &NameNoExt
                EditItems[CurrentGroup].Push({Label: NameNoExt, Path: FPath, Icon: "", IconIdx: 1})
            }
            RefreshRightPane(CurrentGroup)
        } else {
            pId := TL_GetTargetParentId()
            lastId := 0
            for FPath in FileArray {
                IsDir := InStr(FileExist(FPath), "D")
                SplitPath FPath, &FName, , , &NameNoExt
                lbl := IsDir ? FName : NameNoExt
                nType := IsDir ? "Folder" : "App"
                exp := IsDir ? (MsgBox("フォルダー「" lbl "」をサブメニューとして展開しますか？`n（「いいえ」を選ぶとエクスプローラーで開きます）", "フォルダー展開設定", "YesNo Icon?") = "Yes" ? 1 : 0) : 0
                lastId := TL_NextNodeId(EditTLNodes)
                EditTLNodes.Push({Id: lastId, ParentId: pId, Type: nType, Label: lbl, Path: FPath, Icon: "", IconIdx: 1, Expand: exp})
            }
            TL_BuildTreeView(lastId)
        }
    }
    SGui.OnEvent("DropFiles", OnDropFiles)

    BtnSave.OnEvent("Click", (*) => (
        NewHK := HKCtrl.Value != "" ? HKCtrl.Value : "^m",
        SaveCurrentExt(),
        SaveAllConfigToIni(NewHK, EditGroups, EditExts, EditItems),
        TL_ClickMode := RadRight.Value ? "Right" : "Left",
        TL_Nodes := TL_CloneNodes(EditTLNodes),
        TL_SaveToIni(TL_ClickMode, TL_Nodes),
        LoadConfigAndBuildMenus(),
        TL_BuildMenu(),
        SGui.Destroy()
    ))


    BtnCancel.OnEvent("Click", (*) => SGui.Destroy())
    SGui.OnEvent("Close", (*) => SGui.Destroy())

    RefreshRightPane("COMMON")
    SGui.Show("w712 h484")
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

    IconSrc := A_IsCompiled ? A_ScriptFullPath : (FileExist(A_ScriptDir "\lt.ico") ? A_ScriptDir "\lt.ico" : "shell32.dll")
    IconIdx := (!A_IsCompiled && !FileExist(A_ScriptDir "\lt.ico")) ? 222 : 1
    try {
        AGui.Add("Picture", "x20 y20 w48 h48 Icon" IconIdx, IconSrc)
    } catch {
    }

    AGui.SetFont("s11 Bold", "Yu Gothic UI")
    AGui.Add("Text", "x84 y18 w360", AppName " - " AppTitle)

    AGui.SetFont("s9 Norm", "Yu Gothic UI")
    AGui.Add("Text", "x84 y42 w360", "Version " AppVersion "`nCopyright (c) 2026 " AppAuthor)

    AGui.Add("Text", "x20 y84 w420 0x10")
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
; タスクトレイアイコン（左/右クリック切替対応：標準は左=ランチャー/右=整列・設定）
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
Tray.Add("LT について...",     (*) => ShowAboutDialog())
Tray.Add("再起動",             (*) => Reload())
Tray.Add("終了",               (*) => ExitApp())

OnMessage(0x404, TL_OnTrayClick)

TL_OnTrayClick(wParam, lParam, msg, hwnd) {
    global TL_ClickMode, TL_Menu, Tray
    if (lParam = 0x202) {
        if (TL_ClickMode = "Left")
            TL_Menu.Show()
        else
            Tray.Show()
        return 0
    } else if (lParam = 0x205) {
        if (TL_ClickMode = "Right")
            TL_Menu.Show()
        else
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
        } catch {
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
            w := Floor(WorkW / Count)
            x := WorkL + (w * idx)
            WinMove(x - Pad, WorkT, w + (Pad * 2), WorkH + Pad, WinID)
        } else if (Mode = "horizontal") {
            h := Floor(WorkH / Count)
            y := WorkT + (h * idx)
            WinMove(WorkL - Pad, y, WorkW + (Pad * 2), h + Pad, WinID)
        } else if (Mode = "cascade") {
            Offset := idx * 30
            w := Floor(WorkW * 0.75)
            h := Floor(WorkH * 0.75)
            WinMove(WorkL + Offset, WorkT + Offset, w, h, WinID)
        }
    }
}
; =====================================================================
; 【新規機能】トレイランチャー（INI管理・ハイブリッド先読み展開）
; =====================================================================

TL_InitAndLoad() {
    global IniFile, TL_ClickMode, TL_Nodes
    if (IniRead(IniFile, "TrayLauncher", "ClickMode", "") = "") {
        IniWrite("Left", IniFile, "TrayLauncher", "ClickMode")
        IniWrite(2, IniFile, "TrayLauncher", "Count")
        IniWrite("1|0|App|メモ帳|notepad.exe||1|0", IniFile, "TrayLauncher", "Node1")
        IniWrite("2|0|App|電卓|calc.exe|shell32.dll|22|0", IniFile, "TrayLauncher", "Node2")
    }
    TL_ClickMode := IniRead(IniFile, "TrayLauncher", "ClickMode", "Left")
    TL_Nodes := []
    Cnt := Integer(IniRead(IniFile, "TrayLauncher", "Count", 0))
    Loop Cnt {
        Raw := IniRead(IniFile, "TrayLauncher", "Node" A_Index, "")
        if (Raw = "")
            continue
        P := StrSplit(Raw, "|")
        if (P.Length >= 8) {
            TL_Nodes.Push({
                Id:       Integer(P[1]),
                ParentId: Integer(P[2]),
                Type:     P[3],
                Label:    P[4],
                Path:     P[5],
                Icon:     P[6],
                IconIdx:  P[7] != "" ? Integer(P[7]) : 1,
                Expand:   Integer(P[8])
            })
        }
    }
    OnMessage(0x0117, TL_OnInitMenuPopup)
    TL_BuildMenu()
}

TL_SaveToIni(ClickModeStr, NodesArr) {
    global IniFile
    try {
        IniDelete(IniFile, "TrayLauncher")
    } catch {
    }
    IniWrite(ClickModeStr, IniFile, "TrayLauncher", "ClickMode")
    IniWrite(NodesArr.Length, IniFile, "TrayLauncher", "Count")
    for idx, N in NodesArr {
        Line := N.Id "|" N.ParentId "|" N.Type "|" N.Label "|" N.Path "|" N.Icon "|" N.IconIdx "|" N.Expand
        IniWrite(Line, IniFile, "TrayLauncher", "Node" idx)
    }
}

TL_BuildMenu() {
    global TL_Menu, TL_Nodes, TL_PendingSubMenus
    TL_PendingSubMenus := Map()
    TL_Menu := Menu()
    TL_PopulateMenuNodes(TL_Menu, 0)
    if (TL_CountRootNodes() = 0) {
        TL_Menu.Add("（トレイランチャー未登録 - 設定から追加）", (*) => OpenSettingsGui())
    }
}

TL_CountRootNodes() {
    global TL_Nodes
    c := 0
    for N in TL_Nodes {
        if (N.ParentId = 0)
            c++
    }
    return c
}

TL_PopulateMenuNodes(TargetMenu, ParentNodeId) {
    global TL_Nodes
    for N in TL_Nodes {
        if (N.ParentId != ParentNodeId)
            continue
        if (N.Type = "Sep") {
            TargetMenu.Add()
        } else if (N.Type = "SubMenu") {
            SubM := Menu()
            TL_PopulateMenuNodes(SubM, N.Id)
            TargetMenu.Add(N.Label, SubM)
            IcoFile := (N.Icon != "") ? N.Icon : "shell32.dll"
            IcoNum  := (N.Icon != "") ? N.IconIdx : 4
            try {
                TargetMenu.SetIcon(N.Label, IcoFile, IcoNum)
            } catch {
            }
        } else if (N.Type = "Folder") {
            if (N.Expand && DirExist(N.Path)) {
                FolderSub := Menu()
                TL_FillFolderOneLevel(FolderSub, N.Path)
                TargetMenu.Add(N.Label, FolderSub)
            } else {
                TargetMenu.Add(N.Label, TL_MakeRunCallback(N.Path, N.Type))
            }
            IcoFile := (N.Icon != "") ? N.Icon : "shell32.dll"
            IcoNum  := (N.Icon != "") ? N.IconIdx : 4
            try {
                TargetMenu.SetIcon(N.Label, IcoFile, IcoNum)
            } catch {
            }
        } else {
            TargetMenu.Add(N.Label, TL_MakeRunCallback(N.Path, N.Type))
            TL_ApplyNodeIcon(TargetMenu, N)
        }
    }
}

; 開かれたメニュー自身が未充填なら即座にAddし、さらに先頭50件までの孫メニューを先読み
TL_OnInitMenuPopup(wParam, lParam, msg, hwnd) {
    global TL_PendingSubMenus
    OpenedMenu := MenuFromHandle(wParam)
    if !IsObject(OpenedMenu)
        return

    ; 1. 開かれたメニュー自身（51件目以降の項目など）が未充填ならここでAdd（Delete不使用）
    if TL_PendingSubMenus.Has(wParam) {
        SelfInfo := TL_PendingSubMenus[wParam]
        TL_PendingSubMenus.Delete(wParam)
        if (SelfInfo.Type = "Folder") {
            TL_FillFolderOneLevel(OpenedMenu, SelfInfo.Path)
        } else if (SelfInfo.Type = "ExtFile") {
            TL_FillFileExtSubMenu(OpenedMenu, SelfInfo.Path, SelfInfo.GName)
        }
    }

    ; 2. 表示範囲（先頭50件まで）にある未充填の孫メニューだけを高速先読み
    SubHandles := []
    try {
        Cnt := Min(50, DllCall("GetMenuItemCount", "Ptr", wParam, "Int"))
        Loop Cnt {
            hSub := DllCall("GetSubMenu", "Ptr", wParam, "Int", A_Index - 1, "Ptr")
            if (hSub && TL_PendingSubMenus.Has(hSub))
                SubHandles.Push(hSub)
        }
    } catch {
    }
    for hSub in SubHandles {
        Info := TL_PendingSubMenus[hSub]
        TL_PendingSubMenus.Delete(hSub)
        ChildMenu := MenuFromHandle(hSub)
        if !IsObject(ChildMenu)
            continue
        if (Info.Type = "Folder") {
            TL_FillFolderOneLevel(ChildMenu, Info.Path)
        } else if (Info.Type = "ExtFile") {
            TL_FillFileExtSubMenu(ChildMenu, Info.Path, Info.GName)
        }
    }
}
; --- フォルダ内の直下1階層を充填（空の孫Menuを作成してPending登録するだけなのでDelete不要） ---
TL_FillFolderOneLevel(SubM, DirPath) {
    global TL_PendingSubMenus
    SubM.Add("このフォルダを開く", TL_MakeRunCallback(DirPath, "Folder"))
    try {
        SubM.SetIcon("このフォルダを開く", "shell32.dll", 4)
    } catch {
    }
    SubM.Add()

    HasAny := false

    Loop Files, DirPath "\*", "D" {
        if (InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S"))
            continue
        HasAny := true
        ChildSub := Menu()
        SubM.Add(A_LoopFileName, ChildSub)
        TL_PendingSubMenus[ChildSub.Handle] := {Type: "Folder", Path: A_LoopFileFullPath, GName: ""}
        try {
            SubM.SetIcon(A_LoopFileName, "shell32.dll", 4)
        } catch {
        }
    }

    Loop Files, DirPath "\*", "F" {
        if (InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S"))
            continue
        HasAny := true
        FPath := A_LoopFileFullPath
        FName := A_LoopFileName
        MatchedG := TL_MatchExtGroup(FPath)
        if (MatchedG != "") {
            FileSub := Menu()
            SubM.Add(FName, FileSub)
            TL_PendingSubMenus[FileSub.Handle] := {Type: "ExtFile", Path: FPath, GName: MatchedG}
        } else {
            SubM.Add(FName, TL_MakeRunCallback(FPath, "File"))
        }
        TL_SetFileExtIcon(SubM, FName, FPath)
    }

    if (!HasAny) {
        SubM.Add("（空のフォルダー）", (*) => 0)
        SubM.Disable("（空のフォルダー）")
    }
}

TL_MatchExtGroup(FilePath) {
    global GroupNames, GroupExts
    SplitPath FilePath, , , &Ext
    if (Ext = "")
        return ""
    ExtSearch := "," StrLower(Ext) ","
    for GName in GroupNames {
        if (GName = "その他")
            continue
        ExtsStr := "," StrLower(StrReplace(GroupExts[GName], " ", "")) ","
        if InStr(ExtsStr, ExtSearch)
            return GName
    }
    return ""
}

TL_FillFileExtSubMenu(M, FilePath, GName) {
    global GroupItems
    M.Add("既定のアプリで開く", TL_MakeRunCallback(FilePath, "File"))
    M.Add()

    for Item in GroupItems[GName] {
        if (Item.Label = "---") {
            M.Add()
            continue
        }
        if (Item.Path = "CMD_OPENWITH") {
            M.Add(Item.Label, TL_MakeOpenWithCallback(FilePath))
        } else if (SubStr(Item.Path, 1, 4) != "CMD_") {
            M.Add(Item.Label, TL_MakeOpenWithAppCallback(Item.Path, FilePath))
        }
        if (Item.Icon != "") {
            try {
                M.SetIcon(Item.Label, Item.Icon, Item.IconIdx)
            } catch {
            }
        } else if (Item.Path != "" && SubStr(Item.Path, 1, 4) != "CMD_" && FileExist(Item.Path)) {
            try {
                M.SetIcon(Item.Label, Item.Path)
            } catch {
            }
        }
    }
}

TL_MakeRunCallback(TargetPath, NodeType) {
    return (*) => TL_ExecuteNode(TargetPath, NodeType)
}

TL_MakeOpenWithCallback(FilePath) {
    return (*) => Run('rundll32.exe shell32.dll,OpenAs_RunDLL ' FilePath)
}

TL_MakeOpenWithAppCallback(AppPath, FilePath) {
    return (*) => (FileExist(AppPath) || !InStr(AppPath, "\") ? Run('"' AppPath '" "' FilePath '"') : MsgBox("アプリが見つかりません:`n" AppPath))
}

TL_ExecuteNode(TargetPath, NodeType) {
    if (TargetPath = "")
        return
    if (NodeType = "UWP") {
        Run 'explorer.exe shell:AppsFolder\' TargetPath
        return
    }
    if (InStr(TargetPath, "\") && !FileExist(TargetPath)) {
        MsgBox "対象が見つかりません:`n" TargetPath
        return
    }
    Run '"' TargetPath '"'
}

TL_ApplyNodeIcon(MenuObj, Node) {
    if (Node.Icon != "") {
        try {
            MenuObj.SetIcon(Node.Label, Node.Icon, Node.IconIdx)
        } catch {
        }
    } else if (Node.Type = "UWP") {
        try {
            MenuObj.SetIcon(Node.Label, "shell32.dll", 25)
        } catch {
        }
    } else if (Node.Path != "" && FileExist(Node.Path)) {
        TL_SetFileExtIcon(MenuObj, Node.Label, Node.Path)
    }
}



TL_SetFileExtIcon(MenuObj, ItemLabel, FilePath) {
    global TL_ExtIconCache
    SplitPath FilePath, , , &Ext
    LowExt := "." StrLower(Ext)

    if (LowExt = ".exe" || LowExt = ".ico" || LowExt = ".lnk") {
        if FileExist(FilePath) {
            try {
                MenuObj.SetIcon(ItemLabel, FilePath)
            } catch {
            }
        }
        return
    }

    if (Ext != "" && TL_ExtIconCache.Has(LowExt)) {
        C := TL_ExtIconCache[LowExt]
        try {
            MenuObj.SetIcon(ItemLabel, C.File, C.Idx)
        } catch {
        }
        return
    }

    if (Ext != "") {
        SFI := Buffer(A_PtrSize = 8 ? 696 : 352, 0)
        if DllCall("shell32\SHGetFileInfoW", "Str", "dummy" LowExt, "UInt", 0x80, "Ptr", SFI.Ptr, "UInt", SFI.Size, "UInt", 0x111, "UPtr") {
            hIcon := NumGet(SFI, 0, "Ptr")
            if (hIcon) {
                TL_ExtIconCache[LowExt] := {File: "HICON:*" hIcon, Idx: 1}
                try {
                    MenuObj.SetIcon(ItemLabel, "HICON:*" hIcon)
                } catch {
                }
                return
            }
        }
    }

    try {
        MenuObj.SetIcon(ItemLabel, "shell32.dll", 1)
    } catch {
    }
}
; =====================================================================
; 【新規機能】タブ2（トレイランチャー）編集イベント＆専用ダイアログ群
; =====================================================================
TL_CloneNodes(NodesArr) {
    Out := []
    for N in NodesArr
        Out.Push({Id: N.Id, ParentId: N.ParentId, Type: N.Type, Label: N.Label, Path: N.Path, Icon: N.Icon, IconIdx: N.IconIdx, Expand: N.Expand})
    return Out
}

TL_NextNodeId(NodesArr) {
    MaxId := 0
    for N in NodesArr {
        if (N.Id > MaxId)
            MaxId := N.Id
    }
    return MaxId + 1
}

TL_FindNodeById(NodesArr, TargetId) {
    for N in NodesArr {
        if (N.Id = TargetId)
            return N
    }
    return ""
}

TL_DeleteNodeRecursive(NodesArr, TargetId) {
    Loop {
        FoundChild := 0
        for idx, N in NodesArr {
            if (N.ParentId = TargetId) {
                FoundChild := N.Id
                break
            }
        }
        if (FoundChild > 0)
            TL_DeleteNodeRecursive(NodesArr, FoundChild)
        else
            break
    }
    for idx, N in NodesArr {
        if (N.Id = TargetId) {
            NodesArr.RemoveAt(idx)
            break
        }
    }
}

TL_BindTab2Events(SGui, TV, EditTLNodes, &TvIdToNodeId, BuildFn, GetParentFn, BtnSub, BtnApp, BtnUwp, BtnFld, BtnSep, BtnEdt, BtnDel, BtnUp, BtnDn) {
    BtnSub.OnEvent("Click", (*) => (
        IB := InputBox("サブメニュー名を入力してください（例: 仕事ツール）", "サブメニュー追加", "w340 h120"),
        (IB.Result = "OK" && Trim(IB.Value) != "") ? (
            newId := TL_NextNodeId(EditTLNodes),
            EditTLNodes.Push({Id: newId, ParentId: GetParentFn(), Type: "SubMenu", Label: StrReplace(Trim(IB.Value), "|", ""), Path: "", Icon: "shell32.dll", IconIdx: 4, Expand: 0}),
            BuildFn(newId)
        ) : 0
    ))

    BtnApp.OnEvent("Click", (*) => (
        Res := ShowItemEditorDialog(SGui, "", "", "", 1),
        IsObject(Res) ? (
            newId := TL_NextNodeId(EditTLNodes),
            EditTLNodes.Push({Id: newId, ParentId: GetParentFn(), Type: "App", Label: Res.Label, Path: Res.Path, Icon: Res.Icon, IconIdx: Res.IconIdx, Expand: 0}),
            BuildFn(newId)
        ) : 0
    ))

    BtnUwp.OnEvent("Click", (*) => (
        Picked := TL_ShowUwpPickerDialog(SGui),
        IsObject(Picked) ? (
            newId := TL_NextNodeId(EditTLNodes),
            EditTLNodes.Push({Id: newId, ParentId: GetParentFn(), Type: "UWP", Label: Picked.Name, Path: Picked.AppId, Icon: "", IconIdx: 1, Expand: 0}),
            BuildFn(newId)
        ) : 0
    ))

    BtnFld.OnEvent("Click", (*) => (
        Res := TL_ShowFolderEditorDialog(SGui, "", "", 1, "shell32.dll", 4),
        IsObject(Res) ? (
            newId := TL_NextNodeId(EditTLNodes),
            EditTLNodes.Push({Id: newId, ParentId: GetParentFn(), Type: "Folder", Label: Res.Label, Path: Res.Path, Icon: Res.Icon, IconIdx: Res.IconIdx, Expand: Res.Expand}),
            BuildFn(newId)
        ) : 0
    ))

    BtnSep.OnEvent("Click", (*) => (
        newId := TL_NextNodeId(EditTLNodes),
        EditTLNodes.Push({Id: newId, ParentId: GetParentFn(), Type: "Sep", Label: "---", Path: "", Icon: "", IconIdx: 1, Expand: 0}),
        BuildFn(newId)
    ))

    BtnEdt.OnEvent("Click", (*) => (
        selTv := TV.GetSelection(),
        (selTv && TvIdToNodeId.Has(selTv)) ? (
            Node := TL_FindNodeById(EditTLNodes, TvIdToNodeId[selTv]),
            IsObject(Node) ? (
                (Node.Type = "SubMenu") ? (
                    IB := InputBox("サブメニュー名を変更:", "編集", "w340 h120", Node.Label),
                    (IB.Result = "OK" && Trim(IB.Value) != "") ? (Node.Label := StrReplace(Trim(IB.Value), "|", ""), BuildFn(Node.Id)) : 0
                ) : (Node.Type = "Folder") ? (
                    Res := TL_ShowFolderEditorDialog(SGui, Node.Label, Node.Path, Node.Expand, Node.Icon != "" ? Node.Icon : "shell32.dll", Node.IconIdx),
                    IsObject(Res) ? (Node.Label := Res.Label, Node.Path := Res.Path, Node.Expand := Res.Expand, Node.Icon := Res.Icon, Node.IconIdx := Res.IconIdx, BuildFn(Node.Id)) : 0
                ) : (Node.Type = "App" || Node.Type = "UWP") ? (
                    Res := ShowItemEditorDialog(SGui, Node.Label, Node.Path, Node.Icon, Node.IconIdx),
                    IsObject(Res) ? (Node.Label := Res.Label, Node.Path := Res.Path, Node.Icon := Res.Icon, Node.IconIdx := Res.IconIdx, BuildFn(Node.Id)) : 0
                ) : 0
            ) : 0
        ) : 0
    ))

    BtnDel.OnEvent("Click", (*) => (
        selTv := TV.GetSelection(),
        (selTv && TvIdToNodeId.Has(selTv)) ? (
            TL_DeleteNodeRecursive(EditTLNodes, TvIdToNodeId[selTv]),
            BuildFn()
        ) : 0
    ))

    BtnUp.OnEvent("Click", (*) => TL_MoveNodeOrder(EditTLNodes, TV, TvIdToNodeId, BuildFn, -1))
    BtnDn.OnEvent("Click", (*) => TL_MoveNodeOrder(EditTLNodes, TV, TvIdToNodeId, BuildFn, 1))
}

TL_MoveNodeOrder(NodesArr, TV, TvIdToNodeId, BuildFn, Dir) {
    selTv := TV.GetSelection()
    if (!selTv || !TvIdToNodeId.Has(selTv))
        return
    TargetId := TvIdToNodeId[selTv]
    TargetNode := TL_FindNodeById(NodesArr, TargetId)
    if !IsObject(TargetNode)
        return

    Siblings := []
    PosInSib := 0
    for idx, N in NodesArr {
        if (N.ParentId = TargetNode.ParentId) {
            Siblings.Push(idx)
            if (N.Id = TargetId)
                PosInSib := Siblings.Length
        }
    }
    SwapPos := PosInSib + Dir
    if (SwapPos < 1 || SwapPos > Siblings.Length)
        return
    IdxA := Siblings[PosInSib]
    IdxB := Siblings[SwapPos]
    Tmp := NodesArr[IdxA]
    NodesArr[IdxA] := NodesArr[IdxB]
    NodesArr[IdxB] := Tmp
    BuildFn(TargetId)
}

TL_ShowUwpPickerDialog(ParentGui) {
    Picked := ""
    UGui := Gui("+Owner" ParentGui.Hwnd, "ストアアプリ（UWP）一覧から選択")
    UGui.SetFont("s9", "Yu Gothic UI")

    UGui.Add("Text", "x12 y12 w420", "PCにインストールされているストアアプリを選択してください:")
    LVUwp := UGui.Add("ListView", "x12 y34 w440 h280 Grid -Multi", ["アプリ名", "AppUserModelID"])
    LVUwp.ModifyCol(1, 180), LVUwp.ModifyCol(2, 240)

    BtnOk  := UGui.Add("Button", "x282 y324 w80 h26 Default", "追加")
    BtnCnl := UGui.Add("Button", "x372 y324 w80 h26", "キャンセル")

    ShellApp := ComObject("Shell.Application")
    AppsFolder := ShellApp.NameSpace("shell:AppsFolder")
    for Item in AppsFolder.Items {
        PathStr := Item.Path
        if InStr(PathStr, "!") {
            LVUwp.Add("", Item.Name, PathStr)
        }
    }
    LVUwp.ModifyCol(1, "Sort")

    ConfirmUwp() {
        Row := LVUwp.GetNext(0, "Focused")
        if (Row > 0) {
            Picked := {Name: LVUwp.GetText(Row, 1), AppId: LVUwp.GetText(Row, 2)}
            UGui.Destroy()
        }
    }
    LVUwp.OnEvent("DoubleClick", (*) => ConfirmUwp())
    BtnOk.OnEvent("Click", (*) => ConfirmUwp())
    BtnCnl.OnEvent("Click", (*) => UGui.Destroy())
    UGui.OnEvent("Close", (*) => UGui.Destroy())

    UGui.Show("w464 h362")
    WinWaitClose(UGui.Hwnd)
    return Picked
}

TL_ShowFolderEditorDialog(ParentGui, DefLabel, DefPath, DefExpand, DefIcon, DefIdx) {
    Res := ""
    FGui := Gui("+Owner" ParentGui.Hwnd, "フォルダー項目の編集")
    FGui.SetFont("s9", "Yu Gothic UI")

    FGui.Add("Text", "x12 y14 w85", "表示名:")
    EdtLbl := FGui.Add("Edit", "x100 y10 w320 h24", DefLabel)

    FGui.Add("Text", "x12 y46 w85", "フォルダーパス:")
    EdtPth := FGui.Add("Edit", "x100 y42 w265 h24", DefPath)
    BtnBrw := FGui.Add("Button", "x370 y42 w50 h24", "参照...")

    ChkExp := FGui.Add("CheckBox", "x100 y74 w320", "サブメニューとして展開する（オフの場合はエクスプローラーで開く）")
    ChkExp.Value := DefExpand

    FGui.Add("Text", "x12 y106 w85", "アイコン:")
    EdtIco := FGui.Add("Edit", "x100 y102 w130 h24", DefIcon)
    FGui.Add("Text", "x236 y106 w32", "番号:")
    EdtIdx := FGui.Add("Edit", "x270 y102 w45 h24", DefIdx)
    BtnIco := FGui.Add("Button", "x320 y102 w100 h24", "アイコン一覧...")

    BtnOk  := FGui.Add("Button", "x255 y142 w80 h26 Default", "OK")
    BtnCnl := FGui.Add("Button", "x340 y142 w80 h26", "キャンセル")

    BtnBrw.OnEvent("Click", (*) => (
        Sel := DirSelect(, 3, "登録するフォルダーを選択"),
        (Sel != "") ? (
            EdtPth.Value := Sel,
            (EdtLbl.Value = "") ? (SplitPath(Sel, &Nm), EdtLbl.Value := Nm) : 0
        ) : 0
    ))

    BtnIco.OnEvent("Click", (*) => (
        Picked := ShowIconPickerDialog(FGui, Trim(EdtIco.Value) != "" ? Trim(EdtIco.Value) : "shell32.dll"),
        IsObject(Picked) ? (EdtIco.Value := Picked.File, EdtIdx.Value := Picked.Idx) : 0
    ))

    BtnOk.OnEvent("Click", (*) => (
        (Trim(EdtLbl.Value) != "" && Trim(EdtPth.Value) != "") ? (
            Res := {
                Label:   StrReplace(Trim(EdtLbl.Value), "|", ""),
                Path:    StrReplace(Trim(EdtPth.Value), "|", ""),
                Expand:  ChkExp.Value,
                Icon:    StrReplace(Trim(EdtIco.Value), "|", ""),
                IconIdx: IsInteger(EdtIdx.Value) ? Integer(EdtIdx.Value) : 4
            },
            FGui.Destroy()
        ) : MsgBox("表示名とフォルダーパスを入力してください。")
    ))

    BtnCnl.OnEvent("Click", (*) => FGui.Destroy())
    FGui.OnEvent("Close", (*) => FGui.Destroy())

    FGui.Show("w435 h182")
    WinWaitClose(FGui.Hwnd)
    return Res
}
