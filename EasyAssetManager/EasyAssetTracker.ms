macroScript EasyAssetTracker category:"VoidScripts" toolTip:"Easy Asset Tracker"
(
	-- Easy Asset Tracker v3.1 (Responsive)
	-- Features: Collection, Relinking, Dashboard, Recursive Search, Persistence, Zip, Strip Paths, Stop, Fuzzy Search, Cleanup, Archiver
	
	try(destroyDialog EasyAssetTrackerUI)catch()
	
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
	global EasyAssetTrackerWin
	
	global fn EAT_PreSceneCleanup = (
		try(
			if ::EasyAssetTrackerWin != undefined do (
				::EasyAssetTrackerWin.Close()
				::EasyAssetTrackerWin.Dispose()
				::EasyAssetTrackerWin = undefined
			)
		)catch()
	)
	
	global fn installEATCallbacks = (
		try(callbacks.removeScripts id:#EAT_PreSceneOpen)catch()
		try(callbacks.removeScripts id:#EAT_PreSceneNew)catch()
		callbacks.addScript #preFileOpen "EAT_PreSceneCleanup()" id:#EAT_PreSceneOpen
		callbacks.addScript #preFileNew "EAT_PreSceneCleanup()" id:#EAT_PreSceneNew
	)
	try(EasyAssetTrackerWin.Close())catch()

	-- Sub-components
	local form, tabs, tab_dash, tab_assets, tab_relink, tab_tools
	local split_assets
	local lv_assets, pb_health_dn, lbl_stat_total_dn
	local et_path, rdo_rel, ck_org, ck_rel_scene, lb_paths, cb_show_all, btn_show_all, et_search, cms_assets
	local ck_tex, ck_prx, ck_ies, ck_msc, ck_rec, ck_fuz, ck_scn
	local ck_fast, lbl_asset_info, btn_info
	local ck_save_scene, cb_save_mode, et_zip_name
	local pb_relink
	local btn_browse, btn_open, btn_refresh, btn_run, btn_zip, btn_sel_only
	local btn_add, btn_rem, btn_clr, btn_relink_run
	local btn_cleanup, btn_cons, btn_unc, btn_drv, btn_strip, btn_export
	local show_all_assets = false
	local collect_selected_only = false
	-- =========================================================================
	-- LOGIC FUNCTIONS
	-- =========================================================================
	local abortProcess = false
	local currentStats = AssetStats()
	local iniFile = (getDir #userScripts) + "\\EasyAssetTracker_Settings.ini"
	local imgList
	local cachedMaps = undefined
	local cacheTime = 0
	local assetInfoCache = #() -- Array of DataPairs (filename: info)
	local assetCache = #() -- Array of AssetRow
	local assetCacheLower = #() -- Lowercase names for search
	local assetFiltered = #() -- Indices into assetCache
	local assetViewCache = #() -- Cached ListViewItem for VirtualMode
	local assetCacheValid = false
	local lastSceneFile = ""
	local searchTimer
	local relinkTimer
	local relinkState

	struct AssetRow
	(
		name, type, status, path, exists
	)

	struct RelinkState
	(
		missingFiles, searchPaths, scenePath, recursive, fuzzy, fastMode,
		current = 0, relinkCount = 0, lastPercent = -1
	)

	local fndClasses = #(
		#(bitmaptex,#filename),
		#(camera_map_per_pixel,#zbuffer),
		#(VRayHDRI,#HDRIMapName),
		#(VRayProxy,#filename),
		#(VRayBmpFilter,#bitmap),
		#(vray_lens_effects,#glareBitmap,#glareObstacleImage),
		#(CoronaProxy,#filename),
		#(CProxy,#filename),
		#(coronaBitmap,#filename),
		#(Alpha_image,#filename),
		#(Greyscale_image,#filename),
		#(IES_Texture,#file),
		#(OctaneProxy,#file),
		#(RGB_image,#filename),
		#(AlembicObject,#source),
		#(point_Cache,#filename),
		#(FStormBitmap,#fileName),
		#(FStormProxy,#File),
		#(proxy,#file),
		#(fR_Proxy,#proxyFile),
		#(fR_Scatter,#proxyFile),
		#(BitmapHDR,#fileName,#fromLUT),
		#(Plant,#lbwfile),
		#(Forest_Pro,#mapname),
		#(Displace,#bitmap),
		#(CoronaCam,#lutFilename),
		#(BipSlave_Control,#filename),
		#(Redshift_Bitmap,#tex0),
		#(Redshift_Camera_Map,#tex0),
		#(Redshift_Environment,#tex0,#tex1,#tex2,#tex3,#tex4),
		#(Redshift_Normal_Map,#tex0),
		#(RS_Bitmap,#tex0),
		#(RS_Camera_Map,#tex0),
		#(RS_Environment,#tex0,#tex1,#tex2,#tex3,#tex4),
		#(RS_Normal_Map,#tex0),
		#(RS_Sprite,#tex0),
		#(proxyGeometry,#file),
		#(VolumeGeometry,#file),
		#(VRayVolumeGrid,#rendinput)
	)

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
		case type of ( #texture: "textures"; #ies: "ies"; #proxy: "proxies"; #material: "misc"; default: "misc" )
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
	
	fn getMaxYear = (
		local y = (dotNetClass "System.DateTime").Now.Year
		try(
			local v = maxVersion()
			if v != undefined and v.count >= 1 do y = (v[1]/1000) as integer + 1998
		)catch()
		y
	)

	fn getprop inst cls = (
		local prop
		try (prop = (getproperty inst cls)) catch (prop = undefined)
		prop
	)

	fn resolveAssetPath f = (
		if f == undefined or f == "" do return ""
		if doesFileExist f do return f
		local resolved = ""
		try(resolved = mapPaths.getFullFilePath (filenameFromPath f))catch()
		if resolved != undefined and resolved != "" and doesFileExist resolved then resolved else ""
	)

	fn collectExtraAssets = (
		local extra = #()
		-- scan common classes
		for fndClass in fndClasses do (
			local insts = #()
			try (insts = getClassInstances fndClass[1]) catch (insts = #())
			for inst in insts do (
				for i = 2 to fndClass.count do (
					local filename = getprop inst fndClass[i]
					if filename != undefined do (
						if (classof filename) == BitMap do filename = (getproperty filename #filename)
						if filename != "" do append extra filename
					)
				)
			)
		)
		-- xref files
		try(
			for i = 1 to xrefs.getXRefFileCount() do (
				local xf = xrefs.getXRefFile i
				if xf != undefined and xf.filename != undefined and xf.filename != "" do append extra xf.filename
				local md = undefined
				try(md = getMAXFileAssetMetadata xf.filename)catch()
				if md != undefined do (
					for a in md do (
						local fpath = ""
						if isProperty a #filename then fpath = a.filename else if isProperty a #fileName then fpath = a.fileName
						if fpath != "" do append extra fpath
					)
				)
			)
		)catch()
		try(
			for i = 1 to objXRefMgr.recordCount do (
				local xr = objXRefMgr.GetRecord i
				if xr != undefined and xr.srcFileName != undefined and xr.srcFileName != "" do append extra xr.srcFileName
			)
		)catch()
		extra
	)
	
	fn getSelectionNodes = (
		local nodes = #()
		for o in selection do append nodes o
		nodes
	)
	
	fn isInstanceUsedBySelection inst selNodes = (
		if selNodes == undefined or selNodes.count == 0 do return false
		if isValidNode inst do if (findItem selNodes inst) > 0 do return true
		local deps = #()
		try(deps = refs.dependentNodes inst)catch()
		for d in deps where isValidNode d do if (findItem selNodes d) > 0 do return true
		false
	)
	
	fn collectExtraAssetsForSelection selNodes = (
		local extra = #()
		if selNodes == undefined or selNodes.count == 0 do return extra
		for fndClass in fndClasses do (
			local insts = #()
			try (insts = getClassInstances fndClass[1]) catch (insts = #())
			for inst in insts do (
				if isInstanceUsedBySelection inst selNodes do (
					for i = 2 to fndClass.count do (
						local filename = getprop inst fndClass[i]
						if filename != undefined do (
							if (classof filename) == BitMap do filename = (getproperty filename #filename)
							if filename != "" do append extra filename
						)
					)
				)
			)
		)
		extra
	)

	fn buildAssetCache = (
		currentStats = AssetStats()
		assetCache = #()
		assetCacheLower = #()
		local prevSilent = ATSOps.Silent
		ATSOps.Silent = true; ATSOps.Refresh()
		local fileList = #()
		ATSOps.GetFiles &fileList
		ATSOps.Silent = prevSilent

		for f in fileList do (
			if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
			currentStats.total += 1
			local exists = (resolveAssetPath f) != ""
			local type = getExtType f
			local fName = filenameFromPath f
			local status = if exists then "OK" else "MISSING"
			if exists then currentStats.found += 1 else currentStats.missing += 1

			append assetCache (AssetRow name:fName type:type status:status path:f exists:exists)
			append assetCacheLower (toLower fName)
		)
	)

	fn applyFilterAndUpdateList = (
		if lv_assets == undefined do return false
		local filterText = ""
		try(filterText = toLower et_search.Text)catch()
		assetFiltered = #()

		for i = 1 to assetCache.count do (
			local row = assetCache[i]
			local show = case row.type of (
				#texture: ck_tex.Checked
				#proxy: ck_prx.Checked
				#ies: ck_ies.Checked
				default: ck_msc.Checked
			)

			if filterText != "" and (findString assetCacheLower[i] filterText) == undefined do show = false
			if show and (show_all_assets or not row.exists) do append assetFiltered i
		)

		assetViewCache = for i = 1 to assetFiltered.count collect undefined
		lv_assets.VirtualListSize = assetFiltered.count
		lv_assets.Invalidate()

		local missStr = if currentStats.missing > 0 then ("MISSING: " + currentStats.missing as string) else "ALL OK"
		lbl_stat_total_dn.text = "Assets: " + (currentStats.found as string) + "/" + (currentStats.total as string) + "  |  " + missStr
		
		if currentStats.total > 0 then (
			local percent = (currentStats.found as float / currentStats.total as float) * 100
			pb_health_dn.value = percent
		) else pb_health_dn.value = 0
	)

	fn refreshAssetStats force:false = (
		if (not force) and assetCacheValid and lastSceneFile == maxFileName and assetCache.count > 0 then (
			applyFilterAndUpdateList()
		) else (
			buildAssetCache()
			lastSceneFile = maxFileName
			assetCacheValid = true
			applyFilterAndUpdateList()
		)
	)
	
	fn getArchiveBaseName = (
		local name = ""
		try(name = et_zip_name.Text)catch()
		name = trimRight (trimLeft name)
		if name == "" do name = getFilenameFile maxFileName
		if name == "" do name = "Archive"
		if (toLower (getFilenameType name)) == ".zip" do name = getFilenameFile name
		name
	)

	fn getSceneCopyPath rootTarget yearStr = (
		local baseName = if maxFileName != "" then (getFilenameFile maxFileName) else "Scene"
		local ext = getFilenameType maxFileName
		if ext == "" do ext = ".max"
		pathConfig.appendPath rootTarget (baseName + ext)
	)

	fn saveSceneCopy rootTarget yearStr = (
		local targetScene = getSceneCopyPath rootTarget yearStr
		if targetScene == "" do return ""
		local verToken = undefined
		if yearStr != undefined and yearStr != "" do (try(verToken = execute ("#max" + (yearStr as string)))catch())
		if verToken != undefined then (
			try(saveMaxFile targetScene saveAsVersion:verToken useNewFile:true quiet:true)catch( try(saveMaxFile targetScene useNewFile:true quiet:true)catch() )
		) else (
			try(saveMaxFile targetScene useNewFile:true quiet:true)catch()
		)
		if not (doesFileExist targetScene) and maxFileName != "" do try(copyFile maxFileName targetScene)catch()
		targetScene
	)

	fn processAssets basePath useRelative doOrganize doRelink doCollect doArchive doSaveScene saveMode doMove:false selectedOnly:false = (
		if useRelative and maxFilePath == "" do (messageBox "Save scene first!"; return false)
		if not useRelative and not (doesDirectoryExist basePath) do (messageBox "Invalid path"; return false)
		abortProcess = false; pb_health_dn.Value = 0
		
		local rootBase = if useRelative then maxFilePath else basePath
		local rootArchive = if doArchive then (sysInfo.tempDir + "EasyAssetTracker_Temp_" + (random 10000 99999) as string) else rootBase
		local assetsRoot = pathConfig.appendPath rootArchive "assets"
		local prevSilent = ATSOps.Silent
		ATSOps.Silent = true; ATSOps.Refresh()

		local fileList = #()
		if selectedOnly then (
			local selNodes = getSelectionNodes()
			if selNodes.count == 0 do (
				ATSOps.Silent = prevSilent
				messageBox "Select objects to collect/zip, or disable Selected Only."
				return false
			)
			fileList = collectExtraAssetsForSelection selNodes
			if fileList.count == 0 do (
				ATSOps.Silent = prevSilent
				messageBox "No assets found for selected objects."
				return false
			)
		) else (
			ATSOps.GetFiles &fileList
			-- merge extra assets from plugin classes/xrefs
			local extraList = collectExtraAssets()
			if extraList.count > 0 do join fileList extraList
		)
		
		makeDir assetsRoot all:true
		if doSaveScene then (
			saveSceneCopy rootArchive saveMode
		)
		-- unique paths
		local keys = #()
		local uniq = #()
		for f in fileList do (
			if f != undefined and f != "" do (
				local key = toLower f
				if (findItem keys key) == 0 do (append keys key; append uniq f)
			)
		)
		fileList = uniq
		
		local totalFiles = fileList.count
		local currentFile = 0
		local lastPercent = -1
		
		for f in fileList do (
			currentFile += 1
			local percent = if totalFiles > 0 then ((currentFile as float / totalFiles as float) * 100) else 0
			if percent >= (lastPercent + 1) do (pb_health_dn.Value = percent; lastPercent = percent)
			
			if abortProcess do exit
			if (mod currentFile 20) == 0 do windows.processPostedMessages()
			local fileName = filenameFromPath f; if fileName == undefined or fileName == "" or (matchPattern fileName pattern:"*.max") do continue
			local src = resolveAssetPath f
			local targetDir = assetsRoot; if doOrganize do targetDir = pathConfig.appendPath targetDir (getCategoryFolder fileName)
			makeDir targetDir all:true; local newFullPath = pathConfig.appendPath targetDir fileName
			
			if doCollect and (src != "") then (
				local proceed = true
				if doesFileExist newFullPath do (
					if (getFileSize src) == (getFileSize newFullPath) do proceed = false
				)
				if proceed do try( copyFile src newFullPath ) catch()
			)
			if doRelink and not doArchive do (ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newFullPath)
		)
		ATSOps.Silent = prevSilent
		if not abortProcess and doArchive do (
			local zipName = getArchiveBaseName() + ".zip"
			local zipPath = pathConfig.appendPath rootBase zipName
			if doesFileExist zipPath do deleteFile zipPath
			try ( (dotNetClass "System.IO.Compression.ZipFile").CreateFromDirectory rootArchive zipPath; messageBox ("Archive created:\n" + zipPath) ) 
			catch ( messageBox ("Error creating Zip:\n" + getCurrentException()) ); try ( (dotNetClass "System.IO.Directory").Delete rootArchive true ) catch()
		)
		refreshAssetStats force:true
		if not abortProcess do pushPrompt "Process Complete"
	)
	
	fn findFileLimitedDepth root filename maxDepth = (
		local dirClass = dotNetClass "System.IO.Directory"
		local fileClass = dotNetClass "System.IO.File"
		local pathClass = dotNetClass "System.IO.Path"
		local queue = #(#(root, 0))
		while queue.count > 0 do (
			local node = queue[1]; deleteItem queue 1
			local dir = node[1]; local depth = node[2]
			local candidate = pathClass.Combine dir filename
			if fileClass.Exists candidate do return candidate
			if depth < maxDepth do (
				local subs = #()
				try(subs = dirClass.GetDirectories dir)catch()
				for d in subs do append queue #(d, depth + 1)
			)
		)
		""
	)

	fn findMatchForFile fName searchPaths scenePath recursive fuzzy fastMode = (
		local foundPath = ""
		for p in searchPaths do (
			local isRecursive = recursive or (scenePath != "" and p == scenePath)
			if not isRecursive then (
				local directPath = pathConfig.appendPath p fName
				if doesFileExist directPath do (foundPath = directPath; exit)
			) else if fastMode then (
				local limited = findFileLimitedDepth p fName 3
				if limited != "" do (foundPath = limited; exit)
			) else (
					local tempFile = sysInfo.tempDir + "EAT_Search_" + (random 1000 9999) as string + ".txt"
				local cmd = "cmd /c cd /d \"" + p + "\" && dir \"" + fName + "\" /s /b > \"" + tempFile + "\""
				HiddenDOSCommand cmd startpath:p
				if doesFileExist tempFile do (
					local f = openFile tempFile
					while not eof f do (
						local l = readLine f
						if l != "" and doesFileExist l do (foundPath = l; exit)
					)
					close f
					deleteFile tempFile
				)
				if foundPath != "" do exit
			)

			if foundPath == "" and fuzzy do (
				local allFiles = getFiles (p + "\\*.*")
				local maxScan = if fastMode then 1500 else 999999
				local scanned = 0
				for candidate in allFiles do (
					scanned += 1
					if scanned > maxScan do exit
					local cName = filenameFromPath candidate
					if (getLevenshteinDistance fName cName) <= 3 do (foundPath = candidate; exit)
				)
				if foundPath != "" do exit
			)
		)
		foundPath
	)

	fn startRelink recursive fuzzy searchScene fastMode = (
		if relinkTimer != undefined and relinkTimer.Enabled do return false
		if lb_paths.Items.Count == 0 and not searchScene do (messageBox "Please add search paths first."; return false)
		local missingFiles = #()
		ATSOps.Refresh(); local fileList = #(); ATSOps.GetFiles &fileList
		for f in fileList do if not (doesFileExist f) and (filenameFromPath f) != "" do append missingFiles f
		if missingFiles.count == 0 do (messageBox "No missing assets found."; return true)

		local searchPaths = for i = 0 to lb_paths.Items.Count-1 collect lb_paths.Items.Item[i]
		local scenePath = ""
		if searchScene and maxFilePath != "" do (
			scenePath = maxFilePath
			appendIfUnique searchPaths maxFilePath
		)

		relinkState = RelinkState missingFiles:missingFiles searchPaths:searchPaths scenePath:scenePath recursive:recursive fuzzy:fuzzy fastMode:fastMode
		ATSOps.Silent = true
		pb_health_dn.Value = 0
		if pb_relink != undefined do pb_relink.Value = 0
		if btn_relink_run != undefined do btn_relink_run.Enabled = false
		relinkTimer.Start()
	)

	fn relinkTick s e = (
		if relinkState == undefined do (relinkTimer.Stop(); return false)
		local total = relinkState.missingFiles.count
		local batch = 5
		for i = 1 to batch do (
			if relinkState.current >= total do exit
			relinkState.current += 1
			local f = relinkState.missingFiles[relinkState.current]
			local fName = filenameFromPath f
			local newPath = findMatchForFile fName relinkState.searchPaths relinkState.scenePath relinkState.recursive relinkState.fuzzy relinkState.fastMode
			if newPath != "" do (
				ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newPath
				relinkState.relinkCount += 1
			)
		)

		local percent = if total > 0 then ((relinkState.current as float / total as float) * 100) else 0
		if percent >= (relinkState.lastPercent + 1) do (
			pb_health_dn.Value = percent
			if pb_relink != undefined do pb_relink.Value = percent
			relinkState.lastPercent = percent
		)

		if relinkState.current >= total do (
			relinkTimer.Stop()
			ATSOps.Silent = false
			if btn_relink_run != undefined do btn_relink_run.Enabled = true
			refreshAssetStats force:true
			if pb_relink != undefined do pb_relink.Value = 100
			relinkState = undefined
		)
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
		refreshAssetStats force:true; messageBox ("Consolidated " + dupCount as string + " duplicate references.")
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
		refreshAssetStats force:true; messageBox ("Converted " + count as string + " paths.")
	)
	
	fn stripAllPaths = (
		if not (queryBox "Strip all asset paths? This will make assets 'Missing' unless they are in the project folder.") do return false
		local fileList = #(); ATSOps.GetFiles &fileList
		for f in fileList do (
			local fnm = filenameFromPath f
			ATSOps.SelectFiles #(f); ATSOps.RetargetSelection fnm
		)
		refreshAssetStats force:true; messageBox "All paths stripped."
	)
	
	local ck_tex, ck_prx, ck_ies, ck_msc, ck_rec, ck_fuz
	
	fn getSelectedAssetPaths = (
		local targetFiles = #()
		if lv_assets == undefined do return targetFiles
		local sel = lv_assets.SelectedIndices
		if sel == undefined do return targetFiles
		for i = 0 to sel.Count-1 do (
			local idx = sel.Item[i] + 1
			if idx <= assetFiltered.count do (
				local row = assetCache[assetFiltered[idx]]
				append targetFiles row.path
			)
		)
		targetFiles
	)

	fn selectAssetsInScene = (
		local targetFiles = getSelectedAssetPaths()
		if targetFiles.count == 0 do return false
		local selectedNodes = #()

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
		
		if selectedNodes.count > 0 do select selectedNodes
	)
	
	fn openAssetPreview = (
		local targetFiles = getSelectedAssetPaths()
		if targetFiles.count == 0 do return false
		local f = targetFiles[1]
		if doesFileExist f then shellLaunch f "" else messageBox "File not found."
	)
	
	fn updateAssetInfoLabel = (
		if lbl_asset_info == undefined do return false
		local targetFiles = getSelectedAssetPaths()
		if targetFiles.count == 0 do (lbl_asset_info.Text = "Asset Info: -"; return true)
		local f = targetFiles[1]
		if not (doesFileExist f) do (lbl_asset_info.Text = "Asset Info: MISSING"; return true)
		local info = getTextureInfo f
		local resPart = if info[2] != "" then (" | " + info[2]) else ""
		lbl_asset_info.Text = ("Asset Info: " + info[1] + resPart)
	)

	fn generateReport = (
		if assetFiltered.count == 0 do (messageBox "No assets to export."; return false)
		
		local sfd = dotNetObject "System.Windows.Forms.SaveFileDialog"
		sfd.Filter = "CSV Files (*.csv)|*.csv|Text Files (*.txt)|*.txt"
		sfd.FileName = "AssetReport_" + (getFilenameFile maxFileName)
		sfd.RestoreDirectory = true
		
		if sfd.ShowDialog() == (dotNetClass "System.Windows.Forms.DialogResult").OK do (
			local filePath = sfd.FileName
			local fs = createFile filePath
			if fs != undefined then (
				format "Asset Name,Type,Status,Full Path\n" to:fs
				
				for i = 1 to assetFiltered.count do (
					local row = assetCache[assetFiltered[i]]
					local aName = row.name
					local aType = row.type as string
					local aStatus = row.status
					local aPath = row.path
					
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
		local targetFiles = getSelectedAssetPaths()
		if targetFiles.count == 0 do return false
		local newFile = getOpenFileName caption:"Select Replacement Asset"
		if newFile != undefined do (
			local targets = #()
			for i = 1 to targetFiles.count do append targets targetFiles[i]
			ATSOps.ClearSelection()
			ATSOps.SelectFiles targets
			ATSOps.RetargetSelection newFile
			refreshAssetStats force:true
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
		lv.OwnerDraw = false
		lv.VirtualMode = true
	)

	fn lv_RetrieveVirtualItem s e = (
		local idx = e.ItemIndex + 1
		if idx > assetFiltered.count do return false
		local cached = assetViewCache[idx]
		if cached == undefined do (
			local row = assetCache[assetFiltered[idx]]
			local item = dotNetObject "System.Windows.Forms.ListViewItem" row.name
			item.SubItems.Add (row.type as string)
			item.SubItems.Add row.status
			item.Tag = row.path
			item.ImageIndex = if row.exists then 1 else 0
			assetViewCache[idx] = item
			cached = item
		)
		e.Item = cached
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

	fn updateAssetColumns = (
		if lv_assets == undefined do return false
		local w = lv_assets.ClientSize.Width
		if w < 240 do return false
		local typeW = 70
		local statusW = 90
		local assetW = w - typeW - statusW - 6
		if assetW < 80 do assetW = 80
		lv_assets.Columns.Item[0].Width = assetW
		lv_assets.Columns.Item[1].Width = typeW
		lv_assets.Columns.Item[2].Width = statusW
	)

	fn updateSplitDistance = (
		if split_assets == undefined do return false
		local h = split_assets.Height
		local min1 = 220
		local min2 = 220
		local max1 = h - min2 - 4
		if max1 < min1 do return false
		local val = amin #(max1, amax #(min1, 260))
		split_assets.SplitterDistance = val
	)
	
	fn updateSelectedOnlyButton = (
		if btn_sel_only == undefined do return false
		btn_sel_only.Text = if collect_selected_only then "SELECTED ONLY: ON" else "SELECTED ONLY: OFF"
		btn_sel_only.BackColor = if collect_selected_only then clr_success else clr_danger
	)

	fn makeStatusIcon clr = (
		local bmp = dotNetObject "System.Drawing.Bitmap" 16 16
		local g = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		g.SmoothingMode = (dotNetClass "System.Drawing.Drawing2D.SmoothingMode").AntiAlias
		local brush = dotNetObject "System.Drawing.SolidBrush" clr
		g.FillEllipse brush 2 2 12 12
		brush.Dispose()
		g.Dispose()
		bmp
	)
	
	fn createUI = (
		form = dotNetObject "System.Windows.Forms.Form"
		form.Text = "Easy Asset Tracker"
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
		ck_save_scene = dotNetObject "System.Windows.Forms.CheckBox"; ck_save_scene.Text = "Include Scene File"; ck_save_scene.ForeColor = clr_text; ck_save_scene.Checked = true; ck_save_scene.AutoSize = true
		local lbl_save_mode = dotNetObject "System.Windows.Forms.Label"; lbl_save_mode.Text = "Save As Version"; lbl_save_mode.ForeColor = clr_text; lbl_save_mode.AutoSize = true
		cb_save_mode = dotNetObject "System.Windows.Forms.ComboBox"; cb_save_mode.DropDownStyle = (dotNetClass "System.Windows.Forms.ComboBoxStyle").DropDownList; cb_save_mode.Width = 110
		local yearNow = getMaxYear()
		local minYear = amax #(yearNow - 3, 2010)
		for y = yearNow to minYear by -1 do cb_save_mode.Items.Add (y as string)
		cb_save_mode.SelectedIndex = 0
		local lbl_arch = dotNetObject "System.Windows.Forms.Label"; lbl_arch.Text = "Archive Name"; lbl_arch.ForeColor = clr_text; lbl_arch.AutoSize = true
		et_zip_name = dotNetObject "System.Windows.Forms.TextBox"; et_zip_name.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; et_zip_name.BackColor = clr_bg_sec; et_zip_name.ForeColor = clr_text
		try(et_zip_name.Text = (if maxFileName != "" then (getFilenameFile maxFileName) else "Archive"))catch()
		
		tlp_path.Controls.Add rdo_rel; tlp_path.Controls.Add rdo_cus; tlp_path.Controls.Add et_path; tlp_path.Controls.Add tlp_brow; tlp_path.Controls.Add ck_org; tlp_path.Controls.Add ck_rel_scene
		tlp_path.Controls.Add ck_save_scene; tlp_path.Controls.Add lbl_save_mode; tlp_path.Controls.Add cb_save_mode
		tlp_path.Controls.Add lbl_arch; tlp_path.Controls.Add et_zip_name
		gp_path.Controls.Add tlp_path
		tlp_dash.Controls.Add gp_path 0 1

		-- 3. ACTIONS
		btn_refresh = dotNetObject "System.Windows.Forms.Button"; styleButton btn_refresh; btn_refresh.Height = 30; btn_refresh.Text = "REFRESH ASSET CACHE"; btn_refresh.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		
		-- Submit Buttons (50% Split)
		local tlp_submit = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_submit.AutoSize = true; tlp_submit.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Top
		tlp_submit.ColumnCount = 2; tlp_submit.RowCount = 2
		tlp_submit.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_submit.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_submit.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_submit.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Absolute 40)
		
		btn_sel_only = dotNetObject "System.Windows.Forms.Button"; styleButton btn_sel_only w:200 h:26; btn_sel_only.Text = "SELECTED ONLY: OFF"; btn_sel_only.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; btn_sel_only.BackColor = clr_danger
		tlp_submit.Controls.Add btn_sel_only 0 0
		tlp_submit.SetColumnSpan btn_sel_only 2
		
		btn_run = dotNetObject "System.Windows.Forms.Button"; styleButton btn_run; btn_run.Text = "COLLECT"; btn_run.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_submit.Controls.Add btn_run 0 1
		btn_zip = dotNetObject "System.Windows.Forms.Button"; styleButton btn_zip; btn_zip.Text = "ZIP"; btn_zip.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_submit.Controls.Add btn_zip 1 1
		
		tlp_dash.Controls.Add btn_refresh 0 2
		tlp_dash.Controls.Add tlp_submit 0 3

		------------------------------------------------------------------------------------------------------
		-- ASSETS TAB (Split Layout)
		------------------------------------------------------------------------------------------------------
		split_assets = dotNetObject "System.Windows.Forms.SplitContainer"
		split_assets.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		split_assets.Orientation = (dotNetClass "System.Windows.Forms.Orientation").Horizontal
		tab_assets.Controls.Add split_assets
		
		-- TOP: LIST & FILTERS
		local tlp_ass = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_ass.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_ass.RowCount = 4; tlp_ass.ColumnCount = 1
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 100)
		tlp_ass.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		
		local flp_fil = dotNetObject "System.Windows.Forms.FlowLayoutPanel"; flp_fil.AutoSize = true; flp_fil.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		ck_tex = dotNetObject "System.Windows.Forms.CheckBox"; ck_tex.Text = "TEX"; ck_tex.Checked = true; ck_tex.ForeColor = clr_text; ck_tex.Width = 50; flp_fil.Controls.Add ck_tex
		ck_prx = dotNetObject "System.Windows.Forms.CheckBox"; ck_prx.Text = "PRX"; ck_prx.Checked = true; ck_prx.ForeColor = clr_text; ck_prx.Width = 50; flp_fil.Controls.Add ck_prx
		ck_ies = dotNetObject "System.Windows.Forms.CheckBox"; ck_ies.Text = "IES"; ck_ies.Checked = true; ck_ies.ForeColor = clr_text; ck_ies.Width = 50; flp_fil.Controls.Add ck_ies
		ck_msc = dotNetObject "System.Windows.Forms.CheckBox"; ck_msc.Text = "MSC"; ck_msc.Checked = true; ck_msc.ForeColor = clr_text; ck_msc.Width = 50; flp_fil.Controls.Add ck_msc
		btn_show_all = dotNetObject "System.Windows.Forms.Button"; styleButton btn_show_all w:100 h:24; btn_show_all.Text = "MISSING ONLY"; btn_show_all.BackColor = clr_danger; flp_fil.Controls.Add btn_show_all
		
		et_search = dotNetObject "System.Windows.Forms.TextBox"; et_search.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; et_search.BackColor = clr_bg_sec; et_search.ForeColor = clr_text; et_search.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").FixedSingle
		searchTimer = dotNetObject "System.Windows.Forms.Timer"
		searchTimer.Interval = 200
		relinkTimer = dotNetObject "System.Windows.Forms.Timer"
		relinkTimer.Interval = 15
		
		cms_assets = dotNetObject "System.Windows.Forms.ContextMenuStrip"
		local mi_sel = cms_assets.Items.Add "Select in Scene"
		local mi_pre = cms_assets.Items.Add "Preview Asset"
		local mi_rep = cms_assets.Items.Add "Replace Asset"
		imgList = dotNetObject "System.Windows.Forms.ImageList"
		imgList.ImageSize = dotNetObject "System.Drawing.Size" 16 16
		imgList.ColorDepth = (dotNetClass "System.Windows.Forms.ColorDepth").Depth32Bit
		imgList.Images.Add (makeStatusIcon clr_danger)
		imgList.Images.Add (makeStatusIcon clr_success)

		lv_assets = dotNetObject "System.Windows.Forms.ListView"; lv_assets.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; styleListView lv_assets
		lv_assets.ContextMenuStrip = cms_assets
		lv_assets.SmallImageList = imgList
		lv_assets.Columns.Add "Asset" 200; lv_assets.Columns.Add "Type" 60; lv_assets.Columns.Add "Status" 80
		dotNet.addEventHandler lv_assets "RetrieveVirtualItem" lv_RetrieveVirtualItem
		
		local flp_info = dotNetObject "System.Windows.Forms.FlowLayoutPanel"; flp_info.AutoSize = true; flp_info.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		btn_info = dotNetObject "System.Windows.Forms.Button"; styleButton btn_info w:80 h:24; btn_info.Text = "INFO"
		lbl_asset_info = dotNetObject "System.Windows.Forms.Label"; lbl_asset_info.Text = "Asset Info: -"; lbl_asset_info.ForeColor = clr_text; lbl_asset_info.AutoSize = true
		flp_info.Controls.Add btn_info; flp_info.Controls.Add lbl_asset_info
		tlp_ass.Controls.Add flp_fil 0 0; tlp_ass.Controls.Add et_search 0 1; tlp_ass.Controls.Add lv_assets 0 2; tlp_ass.Controls.Add flp_info 0 3
		split_assets.Panel1.Controls.Add tlp_ass
		
		-- BOTTOM: RELINK
		local gp_rel = dotNetObject "System.Windows.Forms.GroupBox"; gp_rel.Text = "SMART RELINK"; gp_rel.ForeColor = clr_text; gp_rel.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		local tlp_rel = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_rel.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_rel.RowCount = 4; tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 100)
		tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").AutoSize)
		tlp_rel.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Absolute 16)
		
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
		ck_fast = dotNetObject "System.Windows.Forms.CheckBox"; ck_fast.Text = "Fast"; ck_fast.ForeColor = clr_text; ck_fast.AutoSize = true; ck_fast.Checked = true; flp_rel_opt.Controls.Add ck_fast
		
		-- Container for Relink Buttons + Checkboxes
		local tlp_rel_mid = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_rel_mid.AutoSize = true; tlp_rel_mid.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_rel_mid.ColumnCount = 1 
		tlp_rel_mid.Controls.Add tlp_rel_btns; tlp_rel_mid.Controls.Add flp_rel_opt
		
		btn_relink_run = dotNetObject "System.Windows.Forms.Button"; styleButton btn_relink_run w:200 h:35; btn_relink_run.Text = "START RELINK"; btn_relink_run.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		
		pb_relink = dotNetObject "System.Windows.Forms.ProgressBar"; pb_relink.Height = 10; pb_relink.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill
		tlp_rel.Controls.Add lb_paths 0 0; tlp_rel.Controls.Add tlp_rel_mid 0 1; tlp_rel.Controls.Add btn_relink_run 0 2; tlp_rel.Controls.Add pb_relink 0 3
		gp_rel.Controls.Add tlp_rel
		split_assets.Panel2.Controls.Add gp_rel
		
		------------------------------------------------------------------------------------------------------
		-- TOOLS TAB (Table Layout)
		------------------------------------------------------------------------------------------------------
		local tlp_tools = dotNetObject "System.Windows.Forms.TableLayoutPanel"; tlp_tools.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Padding = dotNetObject "System.Windows.Forms.Padding" 10
		tlp_tools.ColumnCount = 2; tlp_tools.RowCount = 7
		tlp_tools.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		tlp_tools.ColumnStyles.Add (dotNetObject "System.Windows.Forms.ColumnStyle" (dotNetClass "System.Windows.Forms.SizeType").Percent 50)
		
		for i = 0 to 6 do tlp_tools.RowStyles.Add (dotNetObject "System.Windows.Forms.RowStyle" (dotNetClass "System.Windows.Forms.SizeType").Absolute 40)
		
		btn_cleanup = dotNetObject "System.Windows.Forms.Button"; styleButton btn_cleanup; btn_cleanup.Text = "AUTO-CLEAN UNUSED"; btn_cleanup.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_cleanup 0 0
		tlp_tools.SetColumnSpan btn_cleanup 2

		btn_cons = dotNetObject "System.Windows.Forms.Button"; styleButton btn_cons; btn_cons.Text = "CONSOLIDATE DUPLICATES"; btn_cons.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_cons 0 1
		tlp_tools.SetColumnSpan btn_cons 2
		
		btn_unc = dotNetObject "System.Windows.Forms.Button"; styleButton btn_unc; btn_unc.Text = "TO UNC"; btn_unc.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_unc 0 2
		btn_drv = dotNetObject "System.Windows.Forms.Button"; styleButton btn_drv; btn_drv.Text = "TO DRIVE"; btn_drv.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_drv 1 2
		
		btn_strip = dotNetObject "System.Windows.Forms.Button"; styleButton btn_strip; btn_strip.Text = "STRIP ALL PATHS"; btn_strip.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_strip 0 3
		tlp_tools.SetColumnSpan btn_strip 2

		local btn_xref = dotNetObject "System.Windows.Forms.Button"; styleButton btn_xref; btn_xref.Text = "REFRESH XREFS"; btn_xref.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_xref 0 4
		tlp_tools.SetColumnSpan btn_xref 2
		
		btn_export = dotNetObject "System.Windows.Forms.Button"; styleButton btn_export; btn_export.Text = "EXPORT REPORT"; btn_export.Dock = (dotNetClass "System.Windows.Forms.DockStyle").Fill; tlp_tools.Controls.Add btn_export 0 5
		tlp_tools.SetColumnSpan btn_export 2

		local dummy_row7 = createDummy clr:clr_bg
		tlp_tools.Controls.Add dummy_row7 0 6
		tlp_tools.SetColumnSpan dummy_row7 2
		
		tab_tools.Controls.Add tlp_tools

		-- EVENTS (Restoring all connections)
		dotNet.addEventHandler form "Resize" (fn onResize s e = (updateAssetColumns(); updateSplitDistance()))
		dotNet.addEventHandler form "Shown" (fn onShown s e = updateSplitDistance())
		dotNet.addEventHandler form "FormClosed" (fn onClosed s e = (
			try(searchTimer.Stop())catch()
			try(relinkTimer.Stop())catch()
			try(searchTimer.Dispose())catch()
			try(relinkTimer.Dispose())catch()
			try(dotNet.removeAllEventHandlers searchTimer)catch()
			try(dotNet.removeAllEventHandlers relinkTimer)catch()
			try(dotNet.removeAllEventHandlers form)catch()
			try(if imgList != undefined do imgList.Dispose())catch()
			try(ATSOps.Silent = false)catch()
			EasyAssetTrackerWin = undefined
		))
		dotNet.addEventHandler btn_refresh "Click" (fn onRefresh s e = refreshAssetStats force:true)
		dotNet.addEventHandler btn_browse "Click" (fn onBrowse s e = (local p = getSavePath(); if p != undefined do (et_path.Text = p)))
		dotNet.addEventHandler btn_open "Click" (fn onOpen s e = (local p = if rdo_rel.Checked then (pathConfig.appendPath maxFilePath "Assets") else et_path.Text; if doesDirectoryExist p then shellLaunch p "" else messageBox "Path does not exist"))
		dotNet.addEventHandler btn_sel_only "Click" (fn onSelOnly s e = (collect_selected_only = not collect_selected_only; updateSelectedOnlyButton()))
		dotNet.addEventHandler btn_run "Click" (fn onRun s e = (processAssets et_path.Text rdo_rel.Checked ck_org.Checked ck_rel_scene.Checked true false ck_save_scene.Checked cb_save_mode.Text selectedOnly:collect_selected_only))
		dotNet.addEventHandler btn_zip "Click" (fn onZip s e = (processAssets et_path.Text rdo_rel.Checked ck_org.Checked false true true ck_save_scene.Checked cb_save_mode.Text selectedOnly:collect_selected_only))
		dotNet.addEventHandler ck_tex "CheckedChanged" (fn onC1 s e = applyFilterAndUpdateList())
		dotNet.addEventHandler ck_prx "CheckedChanged" (fn onC2 s e = applyFilterAndUpdateList())
		dotNet.addEventHandler ck_ies "CheckedChanged" (fn onC3 s e = applyFilterAndUpdateList())
		dotNet.addEventHandler ck_msc "CheckedChanged" (fn onC4 s e = applyFilterAndUpdateList())
		dotNet.addEventHandler btn_show_all "Click" (fn onShowAll s e = (
			show_all_assets = not show_all_assets
			btn_show_all.Text = if show_all_assets then "SHOW ALL" else "MISSING ONLY"
			btn_show_all.BackColor = if show_all_assets then clr_success else clr_danger
			applyFilterAndUpdateList()
		))
		dotNet.addEventHandler searchTimer "Tick" (fn onSearchTick s e = (searchTimer.Stop(); applyFilterAndUpdateList()))
		dotNet.addEventHandler relinkTimer "Tick" relinkTick
		dotNet.addEventHandler et_search "TextChanged" (fn onSearch s e = (searchTimer.Stop(); searchTimer.Start()))
		dotNet.addEventHandler lv_assets "DoubleClick" (fn onDbl s e = selectAssetsInScene())
		dotNet.addEventHandler btn_info "Click" (fn onInfo s e = updateAssetInfoLabel())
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
		dotNet.addEventHandler btn_relink_run "Click" (fn onRelinkRun s e = startRelink ck_rec.Checked ck_fuz.Checked ck_scn.Checked ck_fast.Checked)
		dotNet.addEventHandler lb_paths "DragEnter" (fn onDE s e = (if e.Data.GetDataPresent (dotNetClass "DataFormats").FileDrop then e.Effect = (dotNetClass "DragDropEffects").Copy))
		dotNet.addEventHandler lb_paths "DragDrop" (fn onDD s e = (local files = e.Data.GetData (dotNetClass "DataFormats").FileDrop; for f in files do if doesDirectoryExist f do lb_paths.Items.Add f; saveSettings()))
		
		EasyAssetTrackerWin = form
		installEATCallbacks()
		loadSettings()
		updateSelectedOnlyButton()
		updateAssetColumns()
		updateSplitDistance()
		refreshAssetStats()
		local maxHandle = dotNetObject "System.IntPtr" (windows.getMAXHWND())
		local nativeWindow = dotNetObject "System.Windows.Forms.NativeWindow"
		nativeWindow.AssignHandle maxHandle
		form.Show nativeWindow
	)

	createUI()
)
