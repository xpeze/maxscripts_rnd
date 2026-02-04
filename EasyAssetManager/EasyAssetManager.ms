macroScript EasyAssetManager category:"VoidScripts" toolTip:"Easy Asset Manager"
(
	-- Easy Asset Manager v3.1 (Responsive)
	-- Features: Collection, Relinking, Dashboard, Recursive Search, Persistence, Zip, Strip Paths, Stop, Fuzzy Search, Cleanup, Archiver
	
	try(destroyDialog EasyAssetManagerUI)catch()
	
	-- Load Assemblies
	dotNet.loadAssembly "System.IO.Compression.FileSystem"
	dotNet.loadAssembly "System.Drawing"
	dotNet.loadAssembly "System.Windows.Forms"
	
	-- Data Structs
	struct AssetStats 
	(
		total = 0, missing = 0, found = 0,
		tex_tot = 0, tex_miss = 0,
		proxy_tot = 0, proxy_miss = 0,
		ies_tot = 0, ies_miss = 0,
		misc_tot = 0, misc_miss = 0
	)
	
	struct AssetInfo
	(
		name, type, path, size = 0, res = ""
	)
	
	-- Theme Colors & Fonts
	local dColor = dotNetClass "System.Drawing.Color"
	local clr_bg = dColor.FromArgb 30 31 34
	local clr_bg_sec = dColor.FromArgb 45 47 51
	local clr_accent = dColor.FromArgb 20 40 60
	local clr_text = dColor.FromArgb 220 220 220
	local clr_danger = dColor.FromArgb 239 83 80
	local clr_success = dColor.FromArgb 76 175 80
	
	local font_main = dotNetObject "System.Drawing.Font" "Segoe UI" 9
	local font_bold = dotNetObject "System.Drawing.Font" "Segoe UI" 9 (dotNetClass "System.Drawing.FontStyle").Bold
	local dummyStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
	
	fn createDummy clr:undefined = (
		local d = dotNetObject "System.Windows.Forms.Button"
		d.Text = ""; d.Enabled = false; d.FlatStyle = dummyStyle; d.FlatAppearance.BorderSize = 0; 
		if clr != undefined do d.BackColor = clr
		d.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		return d
	)
	
	-- Global Form Reference
	global EasyAssetManagerWin
	try(EasyAssetManagerWin.Close())catch()

	-- Sub-components
	local form, tabs, tab_dash, tab_assets, tab_relink, tab_tools
	local lv_assets, pb_health_dn, lbl_stat_total_dn
	local et_path, rdo_rel, ck_org, ck_rel_scene, lb_paths, cb_show_all, btn_show_all, et_search, cms_assets
	local ck_tex, ck_prx, ck_ies, ck_msc, ck_rec, ck_fuz, ck_scn
	local btn_browse, btn_open, btn_refresh, btn_run, btn_zip
	local btn_add, btn_rem, btn_clr, btn_relink_run
	local btn_cleanup, btn_cons, btn_unc, btn_drv, btn_strip, btn_export
	local show_all_assets = false
	-- =========================================================================
	-- LOGIC FUNCTIONS
	-- =========================================================================
	local abortProcess = false
	local currentStats = AssetStats()
	local iniFile = (getDir #userScripts) + "\\EasyAssetManager_Settings.ini"
	local imgList
	local cachedMaps = undefined
	local cacheTime = 0
	local assetInfoCache = #() -- Array of DataPairs (filename: info)
	
	fn getLevenshteinDistance s t = (
		local n = s.count, m = t.count
		if n == 0 do return m; if m == 0 do return n
		local d = #(); for i = 0 to n do d[i+1] = #(i)
		for j = 0 to m do d[1][j+1] = j
		for i = 1 to n do for j = 1 to m do (
			local cost = if (s[i] == t[j]) then 0 else 1
			d[i+1][j+1] = amin #( (d[i][j+1] + 1), (d[i+1][j] + 1), (d[i][j] + cost) )
		)
		return d[n+1][m+1]
	)
	
	fn getAllMapInstances = (
		if cachedMaps == undefined or (timestamp() - cacheTime) > 5000 do (
			cachedMaps = getClassInstances BitmapTexture
			try(join cachedMaps (getClassInstances (execute "CoronaBitmap")))catch()
			try(join cachedMaps (getClassInstances (execute "VRayBitmap")))catch()
			cacheTime = timestamp()
		)
		cachedMaps
	)
	
	fn invalidateCache = (cachedMaps = undefined) 
	
	fn saveSettings = (
		setINISetting iniFile "Settings" "SearchPathCount" (lb_paths.Items.Count as string)
		for i = 0 to lb_paths.Items.Count-1 do setINISetting iniFile "SearchPaths" ("Path_" + (i+1) as string) (lb_paths.Items.Item[i] as string)
		
		-- Cache Persistence
		setINISetting iniFile "Cache" "LastScene" maxFileName
		setINISetting iniFile "Cache" "Total" (currentStats.total as string)
		setINISetting iniFile "Cache" "Found" (currentStats.found as string)
		setINISetting iniFile "Cache" "Missing" (currentStats.missing as string)
	)
	
	fn loadSettings = (
		local count = (getINISetting iniFile "Settings" "SearchPathCount") as integer
		if count > 0 do (
			lb_paths.Items.Clear()
			for i = 1 to count do (
				local p = getINISetting iniFile "SearchPaths" ("Path_" + i as string)
				if p != "" do lb_paths.Items.Add p
			)
		)
		
		-- Load Cache if scene matches
		if (getINISetting iniFile "Cache" "LastScene") == maxFileName do (
			local t = (getINISetting iniFile "Cache" "Total") as integer
			local f = (getINISetting iniFile "Cache" "Found") as integer
			local m = (getINISetting iniFile "Cache" "Missing") as integer
			lbl_stat_total_dn.text = "Assets: " + f as string + "/" + t as string + "  |  " + (if m > 0 then "MISSING: " + m as string else "ALL OK")
			pb_health_dn.value = (f as float / t as float) * 100
		)
	)
	
	fn getExtType filename = (
		local ext = toLower (getFilenameType filename)
		case of (
			(findItem #(".jpg", ".png", ".exr", ".tif", ".tga", ".bmp", ".ddx", ".hdr") ext > 0): #texture
			(findItem #(".ies", ".ldt") ext > 0): #ies
			(findItem #(".vrmesh", ".cproxy", ".cgeo", ".abc", ".vdb") ext > 0): #proxy
			(findItem #(".vrscan", ".mat") ext > 0): #material
			default: #misc
		)
	)
	
	fn getCategoryFolder filename = (
		local type = getExtType filename
		case type of ( #texture: "Textures"; #ies: "IES"; #proxy: "Proxies"; #material: "Materials"; default: "Misc" )
	)
	
	fn getTextureInfo filename = (
		-- Check cache first
		for c in assetInfoCache where c.v1 == filename do return c.v2
		
		local info = #("0 KB", "")
		try (
			if doesFileExist filename do (
				local fSize = getFileSize filename
				info[1] = if fSize > 1048576 then ((fSize/1048576.0) as string + " MB") else ((fSize/1024.0) as string + " KB")
				
				local ext = toLower (getFilenameType filename)
				if (findItem #(".jpg", ".png", ".tif", ".tga", ".bmp", ".exr", ".hdr") ext > 0) do (
					local bInfo = getBitmapInfo filename
					if bInfo != undefined do info[2] = (bInfo[3] as string + "x" + bInfo[4] as string)
				)
				append assetInfoCache (DataPair filename info)
			)
		) catch()
		info
	)
	
	fn refreshAssetStats = (
		currentStats = AssetStats()
		local prevSilent = ATSOps.Silent
		ATSOps.Silent = true; ATSOps.Refresh()
		local fileList = #()
		ATSOps.GetFiles &fileList
		ATSOps.Silent = prevSilent
		
		lv_assets.BeginUpdate()
		lv_assets.Items.Clear()
		
		local filterText = ""
		try(filterText = toLower et_search.Text)catch()
		
		for f in fileList do (
			if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
			currentStats.total += 1
			local exists = doesFileExist f
			local type = getExtType f
			local fName = filenameFromPath f
			
			-- Filter Logic
			local show = case type of (
				#texture: ck_tex.Checked
				#proxy: ck_prx.Checked
				#ies: ck_ies.Checked
				default: ck_msc.Checked
			)
			
			if filterText != "" and (findString (toLower fName) filterText) == undefined do show = false
			
			if exists then currentStats.found += 1 else currentStats.missing += 1
			
			if show and (show_all_assets or not exists) do (
				local item = lv_assets.Items.Add fName
				item.SubItems.Add (type as string)
				item.SubItems.Add (if exists then "OK" else "MISSING")
				item.Tag = f
			)
		)
		
		lv_assets.EndUpdate()
		
		local missStr = if currentStats.missing > 0 then ("MISSING: " + currentStats.missing as string) else "ALL OK"
		lbl_stat_total_dn.text = "Assets: " + (currentStats.found as string) + "/" + (currentStats.total as string) + "  |  " + missStr
		
		if currentStats.total > 0 then (
			local percent = (currentStats.found as float / currentStats.total as float) * 100
			pb_health_dn.value = percent
		) else pb_health_dn.value = 0
	)
	
	fn processAssets basePath useRelative doOrganize doRelink doCollect doArchive doMove:false = (
		if useRelative and maxFilePath == "" do (messageBox "Save scene first!"; return false)
		if not useRelative and not (doesDirectoryExist basePath) do (messageBox "Invalid path"; return false)
		abortProcess = false; pb_health_dn.Value = 0
		
		local rootTarget = if useRelative then (pathConfig.appendPath maxFilePath "Assets") else basePath
		if doArchive do rootTarget = (sysInfo.tempDir + "EasyAssetManager_Temp_" + (random 10000 99999) as string) 
		makeDir rootTarget all:true; ATSOps.Silent = true; ATSOps.Refresh()
		local fileList = #(); ATSOps.GetFiles &fileList
		
		local totalFiles = fileList.count
		local currentFile = 0
		
		for f in fileList do (
			currentFile += 1
			pb_health_dn.Value = (currentFile as float / totalFiles as float) * 100
			
			if abortProcess do exit; windows.processPostedMessages()
			local fileName = filenameFromPath f; if fileName == undefined or fileName == "" or (matchPattern fileName pattern:"*.max") do continue
			local targetDir = rootTarget; if doOrganize do targetDir = pathConfig.appendPath targetDir (getCategoryFolder fileName)
			makeDir targetDir all:true; local newFullPath = pathConfig.appendPath targetDir fileName
			
			if doCollect and (doesFileExist f) then (
				local proceed = true
				if doesFileExist newFullPath do (
					if (getFileSize f) == (getFileSize newFullPath) do proceed = false
				)
				if proceed do try( copyFile f newFullPath ) catch()
			)
			if doRelink and not doArchive do (ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newFullPath)
		)
		ATSOps.Silent = false
		if not abortProcess and doArchive do (
			local zipPath = if useRelative then (pathConfig.appendPath maxFilePath "Archive.zip") else (pathConfig.appendPath basePath "Archive.zip")
			if doesFileExist zipPath do deleteFile zipPath
			try ( (dotNetClass "System.IO.Compression.ZipFile").CreateFromDirectory rootTarget zipPath; messageBox ("Archive created:\n" + zipPath) ) 
			catch ( messageBox ("Error creating Zip:\n" + getCurrentException()) ); try ( (dotNetClass "System.IO.Directory").Delete rootTarget true ) catch()
		)
		refreshAssetStats()
		if not abortProcess do pushPrompt "Process Complete"
	)
	
	fn searchAndRelink recursive fuzzy searchScene = (
		if lb_paths.Items.Count == 0 and not searchScene do (messageBox "Please add search paths first."; return false)
		local missingFiles = #()
		ATSOps.Refresh(); local fileList = #(); ATSOps.GetFiles &fileList
		for f in fileList do if not (doesFileExist f) and (filenameFromPath f) != "" do append missingFiles f
		
		if missingFiles.count == 0 do (messageBox "No missing assets found."; return true)
		
		local relinkCount = 0
		ATSOps.Silent = true
		
		pb_health_dn.Value = 0
		local current = 0
		
		local searchPaths = for i = 0 to lb_paths.Items.Count-1 collect lb_paths.Items.Item[i]
		if searchScene and maxFilePath != "" do appendIfUnique searchPaths maxFilePath
		
		for f in missingFiles do (
			current += 1
			pb_health_dn.Value = (current as float / missingFiles.count as float) * 100
			windows.processPostedMessages()
			
			local fName = filenameFromPath f
			local found = false
			local newPath = ""
			
			-- Search in paths
			for p in searchPaths do (
				local isRecursive = recursive or (searchScene and p == maxFilePath)
				local searchPattern = if isRecursive then (p + "\\**\\" + fName) else (pathConfig.appendPath p fName)
				local hits = #()
				
				if isRecursive then (
					local tempFile = sysInfo.tempDir + "EAM_Search_" + (random 1000 9999) as string + ".txt"
					local cmd = "cmd /c cd /d \"" + p + "\" && dir \"" + fName + "\" /s /b > \"" + tempFile + "\""
					HiddenDOSCommand cmd startpath:p
					
					if doesFileExist tempFile do (
						local f = openFile tempFile
						while not eof f do (
							local l = readLine f
							if l != "" and doesFileExist l do append hits l
						)
						close f
						deleteFile tempFile
					)
				) else (
					if doesFileExist searchPattern do append hits searchPattern
				)
				
				if hits.count > 0 then (
					found = true; newPath = hits[1] -- Take first match
					exit
				) else if fuzzy do (
					-- Fuzzy Search Fallback
					local allFiles = getFiles (p + "\\*.*")
					for candidate in allFiles do (
						local cName = filenameFromPath candidate
						if (getLevenshteinDistance fName cName) <= 3 do ( -- Threshold 3
							found = true; newPath = candidate; exit
						)
					)
					if found do exit
				)
			)
			
			if found do (
				ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newPath
				relinkCount += 1
			)
		)
		ATSOps.Silent = false
		refreshAssetStats()
		messageBox ("Relinking Complete.\nAssets Relinked: " + relinkCount as string)
	)
	
	fn cleanupUnusedAssets = (
		if not (queryBox "Clean all missing asset references?") do return false
		local fileList = #(); ATSOps.GetFiles &fileList
		local toClean = #()
		for f in fileList do (
			if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
			if not (doesFileExist f) do append toClean f
		)
		if toClean.count > 0 then (
			ATSOps.ClearSelection(); ATSOps.SelectFiles toClean; ATSOps.ClearSelection()
			messageBox ("Found " + toClean.count as string + " missing assets.")
		) else messageBox "No missing assets found."
	)
	
	fn consolidateDuplicates = (
		local fileList = #(); ATSOps.GetFiles &fileList
		local uniqueFiles = #()
		local dupCount = 0
		for f in fileList do (
			local fnm = filenameFromPath f
			local found = false
			for u in uniqueFiles where u[1] == fnm do (
				found = true
				if u[2] != f do (
					ATSOps.SelectFiles #(f); ATSOps.RetargetSelection u[2]
					dupCount += 1
				)
			)
			if not found do append uniqueFiles #(fnm, f)
		)
		refreshAssetStats(); messageBox ("Consolidated " + dupCount as string + " duplicate references.")
	)
	
	fn convertToUNC toUNC:true = (
		local fileList = #(); ATSOps.GetFiles &fileList
		local count = 0
		for f in fileList do (
			local newPath = if toUNC then (pathConfig.normalizePath f) else (pathConfig.unNormalizePath f)
			if newPath != f do (
				ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newPath
				count += 1
			)
		)
		refreshAssetStats(); messageBox ("Converted " + count as string + " paths.")
	)
	
	fn stripAllPaths = (
		if not (queryBox "Strip all asset paths? This will make assets 'Missing' unless they are in the project folder.") do return false
		local fileList = #(); ATSOps.GetFiles &fileList
		for f in fileList do (
			local fnm = filenameFromPath f
			ATSOps.SelectFiles #(f); ATSOps.RetargetSelection fnm
		)
		refreshAssetStats(); messageBox "All paths stripped."
	)
	
	local ck_tex, ck_prx, ck_ies, ck_msc, ck_rec, ck_fuz
	
	fn selectAssetsInScene = (
		if lv_assets.SelectedItems.Count == 0 do return false
		local selectedNodes = #()
		local targetFiles = #()
		for i = 0 to lv_assets.SelectedItems.Count-1 do append targetFiles (lv_assets.SelectedItems.Item[i].Tag)
		
		local allMaps = getClassInstances BitmapTexture
		try(join allMaps (getClassInstances CoronaBitmap))catch()
		try(join allMaps (getClassInstances VRayBitmap))catch()

		for m in allMaps do (
			local fName = try(m.filename)catch("")
			if fName != "" and (findItem targetFiles fName) > 0 do (
				local depNodes = refs.dependentNodes m
				for r in depNodes do if isValidNode r do appendIfUnique selectedNodes r
			)
		)
		
		-- Handle Proxies/IES if needed (Simplified for now)
		for o in objects do (
			local p = try(o.filename)catch(try(o.proxyFilename)catch(""))
			if p != "" and (findItem targetFiles p) > 0 do appendIfUnique selectedNodes o
		)
		
		if selectedNodes.count > 0 then (
			select selectedNodes
			messageBox ("Selected " + selectedNodes.count as string + " objects.")
		) else messageBox "No objects found using these assets in the scene."
	)
	
	fn openAssetPreview = (
		if lv_assets.SelectedItems.Count == 0 do return false
		local f = lv_assets.SelectedItems.Item[0].Tag
		if doesFileExist f then shellLaunch f "" else messageBox "File not found."
	)
	
	fn generateReport = (
		if lv_assets.Items.Count == 0 do (messageBox "No assets to export."; return false)
		
		local sfd = dotNetObject "System.Windows.Forms.SaveFileDialog"
		sfd.Filter = "CSV Files (*.csv)|*.csv|Text Files (*.txt)|*.txt"
		sfd.FileName = "AssetReport_" + (getFilenameFile maxFileName)
		sfd.RestoreDirectory = true
		
		if sfd.ShowDialog() == (dotNetClass "System.Windows.Forms.DialogResult").OK do (
			local filePath = sfd.FileName
			local fs = createFile filePath
			if fs != undefined then (
				format "Asset Name,Type,Status,Full Path\n" to:fs
				
				for i = 0 to lv_assets.Items.Count-1 do (
					local item = lv_assets.Items.Item[i]
					local aName = item.Text
					local aType = item.SubItems.Item[1].Text
					local aStatus = item.SubItems.Item[2].Text
					local aPath = item.Tag
					
					format "%,%,%,%\n" aName aType aStatus aPath to:fs
				)
				
				close fs
				messageBox ("Report saved to:\n" + filePath)
			) else (
				messageBox "Error creating file. Check permissions."
			)
		)
	)
	
	fn replaceAsset = (
		if lv_assets.SelectedItems.Count == 0 do return false
		local newFile = getOpenFileName caption:"Select Replacement Asset"
		if newFile != undefined do (
			local targets = #()
			for i = 0 to lv_assets.SelectedItems.Count-1 do append targets (lv_assets.SelectedItems.Item[i].Tag)
			ATSOps.ClearSelection()
			ATSOps.SelectFiles targets
			ATSOps.RetargetSelection newFile
			refreshAssetStats()
			messageBox "Assets Replaced."
		)
	)
	
	fn styleListView lv = (
		lv.View = (dotNetClass "System.Windows.Forms.View").Details
		lv.FullRowSelect = true
		lv.HeaderStyle = (dotNetClass "System.Windows.Forms.ColumnHeaderStyle").Nonclickable
		lv.BackColor = clr_bg_sec
		lv.ForeColor = clr_text
		lv.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		lv.OwnerDraw = true
	)
	
	fn lv_DrawColumnHeader s e = (
		e.DrawBackground()
		local flags = (dotNetClass "System.Windows.Forms.TextFormatFlags").VerticalCenter
		(dotNetClass "System.Windows.Forms.TextRenderer").DrawText e.Graphics e.Header.Text font_bold e.Bounds clr_text e.BackColor flags
	)
	
	fn lv_DrawSubItem s e = (
		local flags = (dotNetClass "System.Windows.Forms.TextFormatFlags").VerticalCenter
		local status = e.Item.SubItems.Item[2].Text
		local rowClr = if status == "MISSING" then clr_danger else clr_success
		
		if e.ColumnIndex == 0 then (
			local brush = dotNetObject "System.Drawing.SolidBrush" rowClr
			e.Graphics.FillEllipse brush (e.Bounds.X + 2) (e.Bounds.Y + 4) 8 8
			(dotNetClass "System.Windows.Forms.TextRenderer").DrawText e.Graphics e.Item.Text font_main (dotNetObject "System.Drawing.Rectangle" (e.Bounds.X + 15) e.Bounds.Y (e.Bounds.Width - 15) e.Bounds.Height) clr_text flags
		) else (
			(dotNetClass "System.Windows.Forms.TextRenderer").DrawText e.Graphics e.SubItem.Text font_main e.Bounds clr_text flags
		)
	)


	-- =========================================================================
	-- DOTNET UI BUILDER
	-- =========================================================================
	
	fn styleButton btn w:100 h:30 = (
		btn.Size = dotNetObject "System.Drawing.Size" w h
		btn.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
		btn.FlatAppearance.BorderSize = 0
		btn.BackColor = clr_accent
		btn.ForeColor = clr_text
		btn.Font = font_bold
		btn.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
	)
	
	fn createUI = (
		form = dotNetObject "System.Windows.Forms.Form"
		form.Text = "Easy Asset Manager v3.1 (Responsive)"
		form.Size = dotNetObject "System.Drawing.Size" 360 800
		form.MinimumSize = dotNetObject "System.Drawing.Size" 300 600
		form.BackColor = clr_bg
		form.StartPosition = (dotNetClass "System.Windows.Forms.FormStartPosition").CenterScreen
		form.FormBorderStyle = (dotNetClass "System.Windows.Forms.FormBorderStyle").Sizable
		
		tabs = dotNetObject "System.Windows.Forms.TabControl"
		tabs.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		
		tab_dash = dotNetObject "System.Windows.Forms.TabPage" "DASHBOARD"
		tab_assets = dotNetObject "System.Windows.Forms.TabPage" "ASSETS"
		tab_tools = dotNetObject "System.Windows.Forms.TabPage" "TOOLS"
		
		for t in #(tab_dash, tab_assets, tab_tools) do (
			t.BackColor = clr_bg
			tabs.TabPages.Add t
		)
		form.Controls.Add tabs

		------------------------------------------------------------------------------------------------------
		-- DASHBOARD TAB (Table Layout)
		------------------------------------------------------------------------------------------------------
		local tlp_dash = dotNetObject "System.Windows.Forms.TableLayoutPanel"
		tlp_dash.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_dash.ColumnCount = 1; tlp_dash.RowCount = 4
		tlp_dash.Padding = dotNetObject "System.Windows.Forms.Padding" 10
		tlp_dash.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_dash.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_dash.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_dash.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 100)
		tab_dash.Controls.Add tlp_dash

		-- 1. SCENE HEALTH
		local gp_health = dotNetObject "System.Windows.Forms.Panel"; gp_health.AutoSize = true; gp_health.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		local lbl_health = dotNetObject "System.Windows.Forms.Label"; lbl_health.Text = "SCENE HEALTH:"; lbl_health.ForeColor = clr_text; lbl_health.AutoSize = true; lbl_health.Location = dotNetObject "System.Drawing.Point" 0 0
		pb_health_dn = dotNetObject "System.Windows.Forms.ProgressBar"; pb_health_dn.Height = 10; pb_health_dn.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Bottom
		lbl_stat_total_dn = dotNetObject "System.Windows.Forms.Label"; lbl_stat_total_dn.Text = "Assets: 0 / 0 | MISSING: 0"; lbl_stat_total_dn.ForeColor = clr_text; lbl_stat_total_dn.AutoSize = true; lbl_stat_total_dn.Location = dotNetObject "System.Drawing.Point" 0 20
		gp_health.Controls.AddRange #(lbl_health, lbl_stat_total_dn, pb_health_dn)
		gp_health.Height = 50 
		tlp_dash.Controls.Add gp_health 0 0

		-- 2. DESTINATION & OPTIONS
		local gp_path = dotNetObject "System.Windows.Forms.GroupBox"; gp_path.Text = "SETTINGS & PATH"; gp_path.ForeColor = clr_accent; gp_path.AutoSize = true; gp_path.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		local tlp_path = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_path.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_path.AutoSize = true; tlp_path.ColumnCount = 1
		
		rdo_rel = dotNetObject "System.Windows.Forms.RadioButton"; rdo_rel.Text = "Relative (..\\Assets)"; rdo_rel.ForeColor = clr_text; rdo_rel.Checked = true; rdo_rel.AutoSize = true
		local rdo_cus = dotNetObject "System.Windows.Forms.RadioButton"; rdo_cus.Text = "Custom Path"; rdo_cus.ForeColor = clr_text; rdo_cus.AutoSize = true
		et_path = dotNetObject "System.Windows.Forms.TextBox"; et_path.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; et_path.BackColor = clr_bg_sec; et_path.ForeColor = clr_text
		
		-- Browse/Open Buttons (50% Split)
		local tlp_brow = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_brow.Height = 30; tlp_brow.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		tlp_brow.ColumnCount = 2; tlp_brow.RowCount = 1
		tlp_brow.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_brow.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		
		btn_browse = dotNetObject "System.Windows.Forms.Button"; styleButton btn_browse; btn_browse.Text = "BROWSE"; btn_browse.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_brow.Controls.Add btn_browse 0 0
		btn_open = dotNetObject "System.Windows.Forms.Button"; styleButton btn_open; btn_open.Text = "OPEN"; btn_open.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_brow.Controls.Add btn_open 1 0

		ck_org = dotNetObject "System.Windows.Forms.CheckBox"; ck_org.Text = "Organize by Type"; ck_org.ForeColor = clr_text; ck_org.Checked = true; ck_org.AutoSize = true
		ck_rel_scene = dotNetObject "System.Windows.Forms.CheckBox"; ck_rel_scene.Text = "Relink Scene"; ck_rel_scene.ForeColor = clr_text; ck_rel_scene.Checked = true; ck_rel_scene.AutoSize = true
		
		tlp_path.Controls.Add rdo_rel; tlp_path.Controls.Add rdo_cus; tlp_path.Controls.Add et_path; tlp_path.Controls.Add tlp_brow; tlp_path.Controls.Add ck_org; tlp_path.Controls.Add ck_rel_scene
		gp_path.Controls.Add tlp_path
		tlp_dash.Controls.Add gp_path 0 1

		-- 3. ACTIONS
		btn_refresh = dotNetObject "System.Windows.Forms.Button"; styleButton btn_refresh; btn_refresh.Height = 30; btn_refresh.Text = "REFRESH ASSET CACHE"; btn_refresh.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		
		-- Submit Buttons (50% Split)
		local tlp_submit = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_submit.Height = 40; tlp_submit.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		tlp_submit.ColumnCount = 2; tlp_submit.RowCount = 1
		tlp_submit.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_submit.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		
		btn_run = dotNetObject "System.Windows.Forms.Button"; styleButton btn_run; btn_run.Text = "COLLECT"; btn_run.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_submit.Controls.Add btn_run 0 0
		btn_zip = dotNetObject "System.Windows.Forms.Button"; styleButton btn_zip; btn_zip.Text = "ZIP"; btn_zip.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_submit.Controls.Add btn_zip 1 0
		
		tlp_dash.Controls.Add btn_refresh 0 2
		tlp_dash.Controls.Add tlp_submit 0 3

		------------------------------------------------------------------------------------------------------
		-- ASSETS TAB (Split Layout)
		------------------------------------------------------------------------------------------------------
		local split = dotNetObject "System.Windows.Forms.SplitContainer"
		split.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		split.Orientation = (dotNetClass "System.Windows.Forms.Orientation").Horizontal
		split.SplitterDistance = 400
		tab_assets.Controls.Add split
		
		-- TOP: LIST & FILTERS
		local tlp_ass = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_ass.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_ass.RowCount = 3; tlp_ass.ColumnCount = 1
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 100)
		
		local flp_fil = dotNetObject "System.Windows.Forms.FlowLayoutPanel"; flp_fil.AutoSize = true; flp_fil.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		ck_tex = dotNetObject "System.Windows.Forms.CheckBox"; ck_tex.Text = "TEX"; ck_tex.Checked = true; ck_tex.ForeColor = clr_text; ck_tex.Width = 50; flp_fil.Controls.Add ck_tex
		ck_prx = dotNetObject "System.Windows.Forms.CheckBox"; ck_prx.Text = "PRX"; ck_prx.Checked = true; ck_prx.ForeColor = clr_text; ck_prx.Width = 50; flp_fil.Controls.Add ck_prx
		ck_ies = dotNetObject "System.Windows.Forms.CheckBox"; ck_ies.Text = "IES"; ck_ies.Checked = true; ck_ies.ForeColor = clr_text; ck_ies.Width = 50; flp_fil.Controls.Add ck_ies
		ck_msc = dotNetObject "System.Windows.Forms.CheckBox"; ck_msc.Text = "MSC"; ck_msc.Checked = true; ck_msc.ForeColor = clr_text; ck_msc.Width = 50; flp_fil.Controls.Add ck_msc
		btn_show_all = dotNetObject "System.Windows.Forms.Button"; styleButton btn_show_all w:100 h:24; btn_show_all.Text = "MISSING ONLY"; btn_show_all.BackColor = clr_danger; flp_fil.Controls.Add btn_show_all
		
		et_search = dotNetObject "System.Windows.Forms.TextBox"; et_search.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; et_search.BackColor = clr_bg_sec; et_search.ForeColor = clr_text; et_search.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").FixedSingle
		
		cms_assets = dotNetObject "System.Windows.Forms.ContextMenuStrip"
		local mi_sel = cms_assets.Items.Add "Select in Scene"
		local mi_pre = cms_assets.Items.Add "Preview Asset"
		local mi_rep = cms_assets.Items.Add "Replace Asset"
		lv_assets = dotNetObject "System.Windows.Forms.ListView"; lv_assets.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; styleListView lv_assets
		lv_assets.ContextMenuStrip = cms_assets
		lv_assets.Columns.Add "Asset" 200; lv_assets.Columns.Add "Type" 50; lv_assets.Columns.Add "Status" 80
		dotNet.addEventHandler lv_assets "DrawColumnHeader" lv_DrawColumnHeader
		dotNet.addEventHandler lv_assets "DrawSubItem" lv_DrawSubItem
		
		tlp_ass.Controls.Add flp_fil 0 0; tlp_ass.Controls.Add et_search 0 1; tlp_ass.Controls.Add lv_assets 0 2
		split.Panel1.Controls.Add tlp_ass
		
		-- BOTTOM: RELINK
		local gp_rel = dotNetObject "System.Windows.Forms.GroupBox"; gp_rel.Text = "SMART RELINK"; gp_rel.ForeColor = clr_text; gp_rel.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		local tlp_rel = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_rel.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_rel.RowCount = 3; tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 100)
		tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		
		lb_paths = dotNetObject "System.Windows.Forms.ListBox"; lb_paths.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; lb_paths.BackColor = clr_bg_sec; lb_paths.ForeColor = clr_text; lb_paths.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").FixedSingle; lb_paths.AllowDrop = true
		
		-- Relink Buttons (33% Split)
		local tlp_rel_btns = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_rel_btns.Height = 30; tlp_rel_btns.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_btns.AutoSize = true
		tlp_rel_btns.ColumnCount = 3; tlp_rel_btns.RowCount = 1
		tlp_rel_btns.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 33.33)
		tlp_rel_btns.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 33.33)
		tlp_rel_btns.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 33.33)
		
		btn_add = dotNetObject "System.Windows.Forms.Button"; styleButton btn_add; btn_add.Text = "ADD"; btn_add.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_btns.Controls.Add btn_add 0 0
		btn_rem = dotNetObject "System.Windows.Forms.Button"; styleButton btn_rem; btn_rem.Text = "DEL"; btn_rem.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_btns.Controls.Add btn_rem 1 0
		btn_clr = dotNetObject "System.Windows.Forms.Button"; styleButton btn_clr; btn_clr.Text = "CLR"; btn_clr.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_btns.Controls.Add btn_clr 2 0

		-- Relink Options Checkboxes
		local flp_rel_opt = dotNetObject "System.Windows.Forms.FlowLayoutPanel"; flp_rel_opt.AutoSize = true; flp_rel_opt.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		ck_rec = dotNetObject "System.Windows.Forms.CheckBox"; ck_rec.Text = "Recursive"; ck_rec.ForeColor = clr_text; ck_rec.AutoSize = true; flp_rel_opt.Controls.Add ck_rec
		ck_fuz = dotNetObject "System.Windows.Forms.CheckBox"; ck_fuz.Text = "Fuzzy"; ck_fuz.ForeColor = clr_text; ck_fuz.AutoSize = true; flp_rel_opt.Controls.Add ck_fuz
		ck_scn = dotNetObject "System.Windows.Forms.CheckBox"; ck_scn.Text = "Scene Dir"; ck_scn.ForeColor = clr_text; ck_scn.AutoSize = true; ck_scn.Checked = true; flp_rel_opt.Controls.Add ck_scn
		
		-- Container for Relink Buttons + Checkboxes
		local tlp_rel_mid = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_rel_mid.AutoSize = true; tlp_rel_mid.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_mid.ColumnCount = 1 
		tlp_rel_mid.Controls.Add tlp_rel_btns; tlp_rel_mid.Controls.Add flp_rel_opt
		
		btn_relink_run = dotNetObject "System.Windows.Forms.Button"; styleButton btn_relink_run w:200 h:35; btn_relink_run.Text = "START RELINK"; btn_relink_run.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		
		tlp_rel.Controls.Add lb_paths 0 0; tlp_rel.Controls.Add tlp_rel_mid 0 1; tlp_rel.Controls.Add btn_relink_run 0 2
		gp_rel.Controls.Add tlp_rel
		split.Panel2.Controls.Add gp_rel
		
		------------------------------------------------------------------------------------------------------
		-- TOOLS TAB (Table Layout)
		------------------------------------------------------------------------------------------------------
		local tlp_tools = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_tools.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Padding = dotNetObject "System.Windows.Forms.Padding" 10
		tlp_tools.ColumnCount = 2; tlp_tools.RowCount = 8
		tlp_tools.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_tools.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		
		for i = 0 to 7 do tlp_tools.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Absolute 40)
		
		btn_cleanup = dotNetObject "System.Windows.Forms.Button"; styleButton btn_cleanup; btn_cleanup.Text = "AUTO-CLEAN UNUSED"; btn_cleanup.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_cleanup 0 0
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 0
		
		btn_cons = dotNetObject "System.Windows.Forms.Button"; styleButton btn_cons; btn_cons.Text = "CONSOLIDATE DUPLICATES"; btn_cons.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_cons 0 1
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 1
		
		btn_unc = dotNetObject "System.Windows.Forms.Button"; styleButton btn_unc; btn_unc.Text = "TO UNC"; btn_unc.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_unc 0 2
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 2
		
		btn_drv = dotNetObject "System.Windows.Forms.Button"; styleButton btn_drv; btn_drv.Text = "TO DRIVE"; btn_drv.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_drv 0 3
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 3
		
		btn_strip = dotNetObject "System.Windows.Forms.Button"; styleButton btn_strip; btn_strip.Text = "STRIP ALL PATHS"; btn_strip.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_strip 0 4
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 4
		
		local btn_xref = dotNetObject "System.Windows.Forms.Button"; styleButton btn_xref; btn_xref.Text = "REFRESH XREFS"; btn_xref.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_xref 0 5
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 5
		
		btn_export = dotNetObject "System.Windows.Forms.Button"; styleButton btn_export; btn_export.Text = "EXPORT REPORT"; btn_export.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_export 0 6
		tlp_tools.Controls.Add (createDummy clr:clr_bg) 1 6
		
		tab_tools.Controls.Add tlp_tools

		-- EVENTS (Restoring all connections)
		dotNet.addEventHandler btn_refresh "Click" (fn onRefresh s e = refreshAssetStats())
		dotNet.addEventHandler btn_browse "Click" (fn onBrowse s e = (local p = getSavePath(); if p != undefined do (et_path.Text = p)))
		dotNet.addEventHandler btn_open "Click" (fn onOpen s e = (local p = if rdo_rel.Checked then (pathConfig.appendPath maxFilePath "Assets") else et_path.Text; if doesDirectoryExist p then shellLaunch p "" else messageBox "Path does not exist"))
		dotNet.addEventHandler btn_run "Click" (fn onRun s e = (processAssets et_path.Text rdo_rel.Checked ck_org.Checked ck_rel_scene.Checked true false))
		dotNet.addEventHandler btn_zip "Click" (fn onZip s e = (processAssets et_path.Text rdo_rel.Checked ck_org.Checked false true true))
		dotNet.addEventHandler ck_tex "CheckedChanged" (fn onC1 s e = refreshAssetStats())
		dotNet.addEventHandler ck_prx "CheckedChanged" (fn onC2 s e = refreshAssetStats())
		dotNet.addEventHandler ck_ies "CheckedChanged" (fn onC3 s e = refreshAssetStats())
		dotNet.addEventHandler ck_msc "CheckedChanged" (fn onC4 s e = refreshAssetStats())
		dotNet.addEventHandler btn_show_all "Click" (fn onShowAll s e = (
			show_all_assets = not show_all_assets
			btn_show_all.Text = if show_all_assets then "SHOW ALL" else "MISSING ONLY"
			btn_show_all.BackColor = if show_all_assets then clr_success else clr_danger
			refreshAssetStats()
		))
		dotNet.addEventHandler et_search "TextChanged" (fn onSearch s e = refreshAssetStats())
		dotNet.addEventHandler lv_assets "DoubleClick" (fn onDbl s e = selectAssetsInScene())
		dotNet.addEventHandler mi_sel "Click" (fn onMiSel s e = selectAssetsInScene())
		dotNet.addEventHandler mi_pre "Click" (fn onMiPre s e = openAssetPreview())
		dotNet.addEventHandler mi_rep "Click" (fn onMiRep s e = replaceAsset())
		dotNet.addEventHandler btn_cleanup "Click" (fn onCleanup s e = cleanupUnusedAssets())
		dotNet.addEventHandler btn_cons "Click" (fn onCons s e = consolidateDuplicates())
		dotNet.addEventHandler btn_unc "Click" (fn onUNC s e = convertToUNC toUNC:true)
		dotNet.addEventHandler btn_drv "Click" (fn onDrv s e = convertToUNC toUNC:false)
		dotNet.addEventHandler btn_strip "Click" (fn onStrip s e = stripAllPaths())
		dotNet.addEventHandler btn_export "Click" (fn onExp s e = generateReport())
		dotNet.addEventHandler btn_xref "Click" (fn onXref s e = (xrefs.updateAllXRefs(); messageBox "All XRefs Refreshed."))
		dotNet.addEventHandler btn_add "Click" (fn onAdd s e = (local p = getSavePath(); if p != undefined do lb_paths.Items.Add p; saveSettings()))
		dotNet.addEventHandler btn_rem "Click" (fn onRem s e = (if lb_paths.SelectedIndex != -1 do lb_paths.Items.RemoveAt lb_paths.SelectedIndex; saveSettings()))
		dotNet.addEventHandler btn_clr "Click" (fn onClr s e = (lb_paths.Items.Clear(); saveSettings()))
		dotNet.addEventHandler btn_relink_run "Click" (fn onRelinkRun s e = searchAndRelink ck_rec.Checked ck_fuz.Checked ck_scn.Checked)
		dotNet.addEventHandler lb_paths "DragEnter" (fn onDE s e = (if e.Data.GetDataPresent (dotNetClass "DataFormats").FileDrop then e.Effect = (dotNetClass "DragDropEffects").Copy))
		dotNet.addEventHandler lb_paths "DragDrop" (fn onDD s e = (local files = e.Data.GetData (dotNetClass "DataFormats").FileDrop; for f in files do if doesDirectoryExist f do lb_paths.Items.Add f; saveSettings()))
		
		EasyAssetManagerWin = form
		loadSettings()
		refreshAssetStats()
		local maxHandle = dotNetObject "System.IntPtr" (windows.getMAXHWND())
		local nativeWindow = dotNetObject "System.Windows.Forms.NativeWindow"
		nativeWindow.AssignHandle maxHandle
		form.Show nativeWindow
	)

	createUI()
)
