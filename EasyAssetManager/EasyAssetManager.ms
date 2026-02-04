macroScript EasyAssetManager category:"VoidScripts" toolTip:"Easy Asset Manager"
(
	-- Easy Asset Manager v2.0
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
	
	-- Theme Colors
	local clr_bg = (color 30 31 34)
	local clr_header = (color 45 47 51)
	local clr_azure = (color 0 145 255)
	local clr_text = (color 220 220 225)
	
	-- Rollout Prototypes
	local rol_dashboard, rol_missing, rol_relink, rol_tools

	rollout EasyAssetManagerUI "Easy Asset Manager v2.0" width:272 height:730
	(
		label lbl_health "SCENE HEALTH:" pos:[8,4] align:#left
		progressBar pb_health "" color:green width:256 height:6 pos:[8,16]
		progressBar pb_job "" color:clr_azure width:256 height:6 pos:[8,25] visible:false
		
		subRollout theSubRollout "" width:264 height:690 pos:[4,36]
		
		-- =========================================================================
		-- LOGIC FUNCTIONS (INSIDE ROLLOUT)
		-- =========================================================================
		local abortProcess = false
		local currentStats 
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
			setINISetting iniFile "Settings" "SearchPathCount" (rol_relink.lb_searchPaths.Items.Count as string)
			for i = 0 to rol_relink.lb_searchPaths.Items.Count-1 do setINISetting iniFile "SearchPaths" ("Path_" + (i+1) as string) (rol_relink.lb_searchPaths.Items.Item[i] as string)
			setINISetting iniFile "Settings" "SaveVersion" (rol_dashboard.ddl_version.selection as string)
			
			-- Cache Persistence
			setINISetting iniFile "Cache" "LastScene" maxFileName
			setINISetting iniFile "Cache" "Total" (currentStats.total as string)
			setINISetting iniFile "Cache" "Found" (currentStats.found as string)
			setINISetting iniFile "Cache" "Missing" (currentStats.missing as string)
		)
		
		fn loadSettings = (
			local count = (getINISetting iniFile "Settings" "SearchPathCount") as integer
			if count > 0 do (
				rol_relink.lb_searchPaths.Items.Clear()
				for i = 1 to count do (
					local p = getINISetting iniFile "SearchPaths" ("Path_" + i as string)
					if p != "" do rol_relink.lb_searchPaths.Items.Add p
				)
			)
			local ver = (getINISetting iniFile "Settings" "SaveVersion") as integer
			if ver > 0 do rol_dashboard.ddl_version.selection = ver
			
			-- Load Cache if scene matches
			if (getINISetting iniFile "Cache" "LastScene") == maxFileName do (
				local t = (getINISetting iniFile "Cache" "Total") as integer
				local f = (getINISetting iniFile "Cache" "Found") as integer
				local m = (getINISetting iniFile "Cache" "Missing") as integer
				rol_dashboard.lbl_stat_total.text = "Assets: " + f as string + "/" + t as string + "  |  " + (if m > 0 then "MISSING: " + m as string else "ALL OK")
				EasyAssetManagerUI.pb_health.value = (f as float / t as float) * 100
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
		
		fn updatePreview = (
			if rol_dashboard.rdo_location.state == 1 then rol_dashboard.lbl_preview.text = (if maxFilePath != "" then maxFilePath else "<Unsaved>") + "Assets\\"
			else rol_dashboard.lbl_preview.text = rol_dashboard.et_customPath.text
			if rol_dashboard.cb_organize.checked do rol_dashboard.lbl_preview.text += "<Category>\\"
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
		
		fn updateHealthBar stats = (
			if stats.total > 0 then (
				local percent = (stats.found as float / stats.total as float) * 100
				EasyAssetManagerUI.pb_health.value = percent
				local clr = if percent > 90 then green else if percent > 60 then orange else red
				EasyAssetManagerUI.pb_health.color = clr
			) else EasyAssetManagerUI.pb_health.value = 0
		)

		fn refreshAssetStats = (
			currentStats = AssetStats()
			local prevSilent = ATSOps.Silent
			ATSOps.Silent = true; ATSOps.Refresh()
			local fileList = #()
			ATSOps.GetFiles &fileList
			ATSOps.Silent = prevSilent
			
			if rol_missing.lv_missing == undefined do return false
			
			local lv = rol_missing.lv_missing
			lv.Clear(); lv.View = (dotNetClass "System.Windows.Forms.View").Details
			lv.MultiSelect = true; lv.FullRowSelect = true
			lv.Columns.Add "File" 120; lv.Columns.Add "Type" 50; lv.Columns.Add "Path" 120
			lv.SmallImageList = imgList
			
			for f in fileList do (
				if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
				currentStats.total += 1
				local exists = doesFileExist f
				local type = getExtType f
				
				-- Filter logic
				local show = case type of (
					#texture: rol_missing.ckb_filter_tex.checked
					#proxy: rol_missing.ckb_filter_proxy.checked
					#ies: rol_missing.ckb_filter_ies.checked
					default: rol_missing.ckb_filter_misc.checked
				)
				
				local tInfo = if exists then getTextureInfo f else #("MISSING", "")
				
				if not exists then (
					if show do (
						currentStats.missing += 1
						case type of ( #texture: currentStats.tex_miss += 1; #proxy: currentStats.proxy_miss += 1; #ies: currentStats.ies_miss += 1; #misc: currentStats.misc_miss += 1 )
						local item = lv.Items.Add (filenameFromPath f)
						item.SubItems.Add (type as string); item.SubItems.Add "N/A"; item.SubItems.Add "N/A"; item.SubItems.Add (getFilenamePath f); item.ImageIndex = 0 
					)
				) else (
					currentStats.found += 1
				)
				case type of ( #texture: currentStats.tex_tot += 1; #proxy: currentStats.proxy_tot += 1; #ies: currentStats.ies_tot += 1; #misc: currentStats.misc_tot += 1 )
			)
			local missStr = if currentStats.missing > 0 then ("MISSING: " + currentStats.missing as string) else "ALL OK"
			rol_dashboard.lbl_stat_total.text = "Assets: " + (currentStats.found as string) + "/" + (currentStats.total as string) + "  |  " + missStr
			updateHealthBar currentStats
		)
		
		fn stripAllPaths = (
			ATSOps.Silent = true; ATSOps.Refresh()
			local files = #(); ATSOps.GetFiles &files; ATSOps.ClearSelection()
			local count = 0
			for f in files do (
				if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
				ATSOps.SelectFiles #(f); ATSOps.RetargetSelection (filenameFromPath f); count += 1
			)
			ATSOps.Silent = false; invalidateCache(); refreshAssetStats()
			pushPrompt ("Stripped paths from " + count as string + " assets.")
		)
		
		fn exportAssetReport = (
			local savePath = getSaveFileName caption:"Export Asset Report" types:"Text File (*.txt)|*.txt|CSV File (*.csv)|*.csv"
			if savePath == undefined do return false
			ATSOps.Refresh(); local fileList = #(); ATSOps.GetFiles &fileList
			local isCsv = (getFilenameType savePath) == ".csv"; local sep = if isCsv then "," else "\t"
			local f = createFile savePath
			if f == undefined do (messageBox "Failed to create report file."; return false)
			local headerLine = "Filename" + sep + "Type" + sep + "Status" + sep + "Path\n"
			format "%" headerLine to:f
			for asset in fileList do (
				if asset == undefined or asset == "" or (matchPattern (filenameFromPath asset) pattern:"*.max") do continue
				local fname = filenameFromPath asset; local ftype = getExtType asset; local status = if doesFileExist asset then "OK" else "MISSING"; local fpath = getFilenamePath asset
				local line = fname + sep + (ftype as string) + sep + status + sep + fpath + "\n"; format "%" line to:f
			)
			close f; pushPrompt ("Report exported: " + savePath)
		)
		
		fn cleanupUnusedAssets = (
			local unusedMaps = #(); local allMaps = getAllMapInstances()
			for m in allMaps do (
				local myRefs = refs.dependents m; local hasNode = false
				for r in myRefs do if isValidNode r do hasNode = true
				if not hasNode do appendIfUnique unusedMaps m
			)
			if unusedMaps.count > 0 then (
				if queryBox ("Found " + unusedMaps.count as string + " unused maps. Delete them from scene memory?") then (
					local count = 0
					for m in unusedMaps do (
						try (
							-- Find all materials/maps referencing this map and clear them
							local myDeps = refs.dependents m
							for d in myDeps do (
								local props = getPropNames d
								for p in props do (
									try ( if getProperty d p == m do setProperty d p undefined ) catch()
								)
							)
							-- We can't explicitly "delete" a map from memory in Maxscript,
							-- but clearing all references and running GC will effectively remove it.
							m = undefined
							count += 1
						) catch()
					)
					freeSceneBitmaps()
					gc()
					pushPrompt ("Cleaned " + count as string + " unused maps.")
					refreshAssetStats()
				)
			) else pushPrompt "No unused maps found."
		)

		fn selectDependentObjects fName = (
			local selNodes = #(); local allMaps = getAllMapInstances(); local targetName = toLower fName
			for m in allMaps do (
				local fProp = undefined
				if hasProperty m "filename" then fProp = m.filename
				else if hasProperty m "bitmap" and m.bitmap != undefined then fProp = m.bitmap.filename 
				if fProp != undefined and (toLower (filenameFromPath fProp)) == targetName do (
					local myRefs = refs.dependents m
					for r in myRefs do if isValidNode r and not (isKindOf r TargetObject) do appendIfUnique selNodes r
				)
			)
			if selNodes.count > 0 then (select selNodes; pushPrompt ("Selected " + selNodes.count as string + " objects."); max views redraw)
			else pushPrompt "No objects found using this asset."
		)

		fn findFileRecursive root pattern = (
			try (
				local cleanRoot = (trimRight root "\\/"); local dirIO = dotNetClass "System.IO.Directory"
				local searchOpt = (dotNetClass "System.IO.SearchOption").AllDirectories; local res = dirIO.GetFiles cleanRoot pattern searchOpt
				if res.count > 0 then res[1] else undefined
			) catch ( undefined )
		)
		
		fn findFileFuzzy root fName ignoreExt:false fuzzy:false = (
			try (
				local dirIO = dotNetClass "System.IO.Directory"; local allFiles = dirIO.GetFiles root "*" (dotNetClass "System.IO.SearchOption").AllDirectories
				local targetName = toLower fName; if ignoreExt do targetName = getFilenameFile targetName
				local bestMatch = undefined; local bestScore = 9999
				for f in allFiles do (
					local fBase = toLower (filenameFromPath f); if ignoreExt do fBase = getFilenameFile fBase
					if fBase == targetName then return f 
					if fuzzy do ( local dist = getLevenshteinDistance fBase targetName; if dist < 4 and dist < bestScore do (bestScore = dist; bestMatch = f) )
				)
				return bestMatch
			) catch(undefined)
		)

		fn searchAndRelink = (
			abortProcess = false; rol_dashboard.btn_stop.visible = true
			local lv = rol_missing.lv_missing; local missingFiles = #() 
			for i = 0 to lv.Items.Count-1 do append missingFiles (lv.Items.Item[i].Text)
			if missingFiles.count == 0 do (messageBox "No missing files to relink."; rol_dashboard.btn_stop.visible = false; return false)
			
			local searchDirs = #()
			for i = 0 to rol_relink.lb_searchPaths.Items.Count-1 do append searchDirs (rol_relink.lb_searchPaths.Items.Item[i] as string)
			if rol_relink.chk_scene.checked and maxFilePath != "" do appendIfUnique searchDirs maxFilePath
			
			EasyAssetManagerUI.pb_job.visible = true; EasyAssetManagerUI.pb_job.value = 0
			local resolvedCount = 0; ATSOps.Silent = true
			
			local totalFiles = missingFiles.count
			local currentIdx = 0
			
			for fName in missingFiles do (
				currentIdx += 1; EasyAssetManagerUI.pb_job.value = (currentIdx as float / totalFiles as float) * 100
				
				if abortProcess do exit; windows.processPostedMessages()
				local foundPath = undefined
				for d in searchDirs while foundPath == undefined do (
					if abortProcess do exit; local root = (trimRight d "\\/")
					if not rol_relink.chk_ignoreExt.checked and not rol_relink.chk_fuzzy.checked then (
						local p = root + "\\" + fName; if doesFileExist p then foundPath = p
						else if rol_relink.chk_rec.checked or (maxFilePath != "" and d == maxFilePath) then foundPath = findFileRecursive root fName
					) else foundPath = findFileFuzzy root fName ignoreExt:rol_relink.chk_ignoreExt.checked fuzzy:rol_relink.chk_fuzzy.checked
				)
				if foundPath != undefined do (
					ATSOps.Refresh(); local allFiles = #(); ATSOps.GetFiles &allFiles
					for old in allFiles do ( if (filenameFromPath old) == fName do (ATSOps.ClearSelection(); ATSOps.SelectFiles #(old); ATSOps.RetargetSelection foundPath; resolvedCount += 1) )
				)
			)
			ATSOps.Silent = false; refreshAssetStats(); rol_dashboard.btn_stop.visible = false; EasyAssetManagerUI.pb_job.visible = false
			if abortProcess then messageBox "Process Stopped by User." else pushPrompt ("Relinked " + (resolvedCount as string) + " assets.") 
		)

		fn getUNCFromPath drivePath = (
			try (
				if (substring drivePath 2 2) != ":\\" do return drivePath
				local driveLetter = toUpper (substring drivePath 1 2)
				local searcher = dotNetObject "System.Management.ManagementObjectSearcher" ("Select * From Win32_LogicalDisk Where DeviceID = '" + driveLetter + "'")
				local results = searcher.Get()
				local it = results.GetEnumerator()
				local networkPath = undefined
				while it.MoveNext() do ( networkPath = it.Current.Item["ProviderName"] )
				if networkPath != undefined then (
					local remainder = substring drivePath 3 -1
					return (pathConfig.appendPath networkPath remainder)
				)
			) catch()
			drivePath
		)

		fn getDriveFromUNC uncPath = (
			try (
				if (substring uncPath 1 2) != "\\\\" do return uncPath
				local dIO = dotNetClass "System.IO.DriveInfo"
				local drives = dIO.GetDrives()
				for d in drives where d.DriveType == d.DriveType.Network do (
					local provider = d.Name -- Network drives often don't expose provider easily via DriveInfo
					-- Better way: check all mapped drives via WMI
				)
				-- Simplified approach: just check if the UNC starts with a known provider
				local searcher = dotNetObject "System.Management.ManagementObjectSearcher" "Select * From Win32_LogicalDisk Where DriveType = 4"
				local results = searcher.Get()
				local it = results.GetEnumerator()
				while it.MoveNext() do (
					local provider = it.Current.Item["ProviderName"]
					if provider != undefined and (matchPattern uncPath pattern:(provider + "*")) do (
						local drive = it.Current.Item["DeviceID"]
						local remainder = substring uncPath (provider.count + 1) -1
						return (drive + remainder)
					)
				)
			) catch()
			uncPath
		)

		fn togglePathsToUNC = (
			ATSOps.Silent = true; ATSOps.Refresh()
			local files = #(); ATSOps.GetFiles &files; local count = 0
			for f in files do (
				if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
				local unc = getUNCFromPath f
				if unc != f do ( ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection unc; count += 1 )
			)
			ATSOps.Silent = false; invalidateCache(); refreshAssetStats()
			pushPrompt ("Converted " + count as string + " paths to UNC.")
		)

		fn togglePathsToDrive = (
			ATSOps.Silent = true; ATSOps.Refresh()
			local files = #(); ATSOps.GetFiles &files; local count = 0
			for f in files do (
				if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
				local drv = getDriveFromUNC f
				if drv != f do ( ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection drv; count += 1 )
			)
			ATSOps.Silent = false; invalidateCache(); refreshAssetStats()
			pushPrompt ("Converted " + count as string + " paths to Drive Letters.")
		)

		fn consolidateDuplicates = (
			ATSOps.Silent = true; ATSOps.Refresh()
			local files = #(); ATSOps.GetFiles &files
			local nameMap = DataPair #() #() -- Keys: filenames (lowercase), Values: arrays of full paths
			for f in files do (
				if f == undefined or f == "" or (matchPattern (filenameFromPath f) pattern:"*.max") do continue
				local fname = toLower (filenameFromPath f)
				local idx = findItem nameMap.v1 fname
				if idx == 0 then ( append nameMap.v1 fname; append nameMap.v2 #(f) )
				else ( appendIfUnique nameMap.v2[idx] f )
			)
			
			local consolidatedCount = 0
			for i = 1 to nameMap.v1.count do (
				local paths = nameMap.v2[i]
				if paths.count > 1 then (
					-- Pick the best path (first existing one)
					local bestPath = undefined
					for p in paths while bestPath == undefined do ( if doesFileExist p do bestPath = p )
					if bestPath == undefined do bestPath = paths[1] -- Fallback to first one
					
					for p in paths where p != bestPath do (
						ATSOps.ClearSelection(); ATSOps.SelectFiles #(p); ATSOps.RetargetSelection bestPath
						consolidatedCount += 1
					)
				)
			)
			ATSOps.Silent = false; invalidateCache(); refreshAssetStats()
			pushPrompt ("Consolidated " + consolidatedCount as string + " duplicate references.")
		)

		fn processAssets basePath useRelative doOrganize doRelink doCollect doArchive archiveVer doMove:false = (
			if useRelative and maxFilePath == "" do (messageBox "Save scene first!"; return false)
			if not useRelative and not (doesDirectoryExist basePath) do (messageBox "Invalid path"; return false)
			abortProcess = false; rol_dashboard.btn_stop.visible = true; rol_dashboard.btn_run.enabled = false; rol_dashboard.btn_archive.enabled = false
			EasyAssetManagerUI.pb_job.visible = true; EasyAssetManagerUI.pb_job.value = 0
			
			local rootTarget = if useRelative then (pathConfig.appendPath maxFilePath "Assets") else basePath
			if doArchive do rootTarget = (sysInfo.tempDir + "EasyAssetManager_Temp_" + (random 10000 99999) as string) 
			makeDir rootTarget all:true; ATSOps.Silent = true; ATSOps.Refresh()
			local fileList = #(); ATSOps.GetFiles &fileList
			
			local totalFiles = fileList.count
			local currentFile = 0
			
			for f in fileList do (
				currentFile += 1
				EasyAssetManagerUI.pb_job.value = (currentFile as float / totalFiles as float) * 100
				
				if abortProcess do exit; windows.processPostedMessages()
				local fileName = filenameFromPath f; if fileName == undefined or fileName == "" or (matchPattern fileName pattern:"*.max") do continue
				local targetDir = rootTarget; if doOrganize do targetDir = pathConfig.appendPath targetDir (getCategoryFolder fileName)
				makeDir targetDir all:true; local newFullPath = pathConfig.appendPath targetDir fileName
				
				if doCollect and (doesFileExist f) then (
					local proceed = true
					-- Incremental logic
					if doesFileExist newFullPath do (
						local oldSize = getFileSize f
						local newSize = getFileSize newFullPath
						if oldSize == newSize do proceed = false -- Skip if same size
					)
					
					if proceed do (
						try (
							if doMove then (
								copyFile f newFullPath
								if doesFileExist newFullPath do deleteFile f
							) else copyFile f newFullPath
						) catch()
					)
				)
				if doRelink and not doArchive do (ATSOps.ClearSelection(); ATSOps.SelectFiles #(f); ATSOps.RetargetSelection newFullPath)
			)
			ATSOps.Silent = false; EasyAssetManagerUI.pb_job.visible = false
			if not abortProcess and rol_dashboard.cb_saveScene.checked do (
				local maxName = if maxFileName != "" then maxFileName else "Untitled.max"; local savePath = rootTarget + "\\" + maxName
				if archiveVer == "Current" or archiveVer == undefined then saveMaxFile savePath useNewFile:false quiet:true
				else (
					local vObj = 2024; if archiveVer == "2024" do vObj = 2024; if archiveVer == "2023" do vObj = 2023; if archiveVer == "2022" do vObj = 2022; if archiveVer == "2021" do vObj = 2021
					saveMaxFile savePath saveAsVersion:vObj useNewFile:false quiet:true
				)
			)
			if not abortProcess and doArchive do (
				local zipPath = if useRelative then (pathConfig.appendPath maxFilePath "Archive.zip") else (pathConfig.appendPath basePath "Archive.zip")
				if doesFileExist zipPath do deleteFile zipPath
				try ( (dotNetClass "System.IO.Compression.ZipFile").CreateFromDirectory rootTarget zipPath; messageBox ("Archive created:\n" + zipPath) ) 
				catch ( messageBox ("Error creating Zip:\n" + getCurrentException()) ); try ( (dotNetClass "System.IO.Directory").Delete rootTarget true ) catch()
			)
			invalidateCache(); refreshAssetStats(); rol_dashboard.btn_stop.visible = false; rol_dashboard.btn_run.enabled = true; rol_dashboard.btn_archive.enabled = true
			if abortProcess then messageBox "Process Stopped." else if not doArchive do pushPrompt "Process Complete"
		)

		fn resizeTexture filename targetRes:2048 = (
			try (
				if not doesFileExist filename do return false
				local img = (dotNetClass "System.Drawing.Image").FromFile filename
				local w = img.Width; local h = img.Height
				if w <= targetRes and h <= targetRes then ( img.Dispose(); return true )
				
				local scale = amin #((targetRes as float / w), (targetRes as float / h))
				local nw = (w * scale) as integer; local nh = (h * scale) as integer
				
				-- Get format BEFORE disposing original image
				local fmt = img.RawFormat
				
				local newImg = dotNetObject "System.Drawing.Bitmap" nw nh
				local g = (dotNetClass "System.Drawing.Graphics").FromImage newImg
				g.InterpolationMode = (dotNetClass "System.Drawing.Drawing2D.InterpolationMode").HighQualityBicubic
				g.DrawImage img 0 0 nw nh
				
				-- Now safe to dispose original image and graphics
				img.Dispose()
				g.Dispose()
				
				-- Save resized image to temp location
				local tempPath = pathConfig.appendPath (sysInfo.tempDir) (filenameFromPath filename)
				newImg.Save tempPath fmt
				newImg.Dispose()
				
				-- Replace original
				deleteFile filename
				copyFile tempPath filename
				deleteFile tempPath
				return true
			) catch ( return false )
		)

		fn lv_missing_MouseUp arg = (
			local lv = rol_missing.lv_missing
			if arg.Button == arg.Button.Right do (
				if lv.SelectedItems.Count > 0 do (
					local ctxMenu = dotNetObject "System.Windows.Forms.ContextMenuStrip"; local selectedFiles = #()
					for i = 0 to lv.SelectedItems.Count-1 do append selectedFiles (lv.SelectedItems.Item[i].Text)
					local item1 = ctxMenu.Items.Add "Copy Filename(s)"; item1.Tag = selectedFiles
					local item2 = ctxMenu.Items.Add "Google Search"; item2.Tag = selectedFiles[1]
					local item3 = ctxMenu.Items.Add "Select Dependent Objects"; item3.Tag = selectedFiles
					ctxMenu.Items.Add (dotNetObject "System.Windows.Forms.ToolStripSeparator")
					local item4 = ctxMenu.Items.Add "RESIZE TO 2K (Optimized)"; item4.Tag = selectedFiles
					
					dotNet.addEventHandler item1 "Click" (fn onCopy s e = (local txt = ""; for f in s.Tag do txt += f + "\n"; setClipBoardText txt))
					dotNet.addEventHandler item2 "Click" (fn onGoogle s e = (shellLaunch ("http://google.com/search?q=" + s.Tag) ""))
					dotNet.addEventHandler item3 "Click" (fn onSelect s e = (
						local allNodes = #(); local allMaps = EasyAssetManagerUI.getAllMapInstances()
						for fname in s.Tag do (
							local targetName = toLower fname
							for m in allMaps do (
								local fProp = undefined; if hasProperty m "filename" then fProp = m.filename else if hasProperty m "bitmap" and m.bitmap != undefined then fProp = m.bitmap.filename
								if fProp != undefined and (toLower (filenameFromPath fProp)) == targetName do (
									local myRefs = refs.dependents m; for r in myRefs do if isValidNode r and not (isKindOf r TargetObject) do appendIfUnique allNodes r
								)
							)
						)
						if allNodes.count > 0 then (select allNodes; pushPrompt ("Selected " + allNodes.count as string + " objects."); max views redraw)
						else pushPrompt "No objects found using selected assets."
					))
					dotNet.addEventHandler item4 "Click" (fn onResize s e = (
						if queryBox "Resize selected textures to max 2048px? This overwrites original files!" then (
							local count = 0
							local allMaps = EasyAssetManagerUI.getAllMapInstances()
							for fName in s.Tag do (
								local targetName = toLower fName; local foundPath = undefined
								for m in allMaps while foundPath == undefined do (
									local fProp = undefined; if hasProperty m "filename" then fProp = m.filename else if hasProperty m "bitmap" and m.bitmap != undefined then fProp = m.bitmap.filename
									if fProp != undefined and (toLower (filenameFromPath fProp)) == targetName do foundPath = fProp
								)
								if foundPath != undefined and doesFileExist foundPath do ( if EasyAssetManagerUI.resizeTexture foundPath targetRes:2048 do count += 1 )
							)
							pushPrompt ("Resized " + count as string + " textures.")
							EasyAssetManagerUI.refreshAssetStats()
						)
					))
					ctxMenu.Show lv (dotNetObject "System.Drawing.Point" arg.x arg.y)
				)
			)
		)

		fn lv_missing_DoubleClick arg = (
			local lv = rol_missing.lv_missing
			if lv.SelectedItems.Count > 0 do ( for i = 0 to lv.SelectedItems.Count-1 do EasyAssetManagerUI.selectDependentObjects (lv.SelectedItems.Item[i].Text) )
		)

	on EasyAssetManagerUI open do (
		currentStats = AssetStats(); imgList = dotNetObject "System.Windows.Forms.ImageList"; imgList.ImageSize = dotNetObject "System.Drawing.Size" 16 16
		
		AddSubRollout theSubRollout rol_dashboard
		AddSubRollout theSubRollout rol_missing
		AddSubRollout theSubRollout rol_relink
		AddSubRollout theSubRollout rol_tools
		
		rol_dashboard.open = true; rol_missing.open = true; rol_relink.open = false; rol_tools.open = false
		
		loadSettings()
		updatePreview()
		refreshAssetStats()
	)
		
		on EasyAssetManagerUI resized size do ( 
			theSubRollout.width = size.x - 8
			theSubRollout.height = size.y - 40 
		)
	)

	rollout rol_dashboard "1. COLLECTION DASHBOARD"
	(
		group "Destination"
		(
			radiobuttons rdo_location "" labels:#("Relative (..\\Assets)", "Custom Path") default:1 columns:1 align:#left offset:[4,0]
			label lbl_p "Current Path:" align:#left offset:[4,4]
			edittext et_customPath "" text:"C:\\" readOnly:false enabled:false width:232 align:#left offset:[4,0]
			button btn_pickPath "BROWSE..." width:116 height:20 across:2 align:#left offset:[4,4] enabled:false
			button btn_openFolder "OUTPUT" width:116 height:20 align:#right offset:[-4,4]
			label lbl_preview " ..\\Assets\\" style_sunkenedge:true width:232 height:16 align:#left offset:[4,4]
		)
		group "Processing Options"
		(
			checkbox cb_organize "Organize by Type (Textures/Proxies)" checked:true align:#left
			checkbox cb_relink "Relink Scene to New Location" checked:true align:#left
			checkbox cb_moveFiles "Move Files (Delete Source)" checked:false align:#left tooltip:"WARNING: This will delete files from the original location after copying."
			checkbox cb_saveScene "Save Copy of Max File" checked:true align:#left tooltip:"Saves the .max scene into the root of the collection folder"
			label lbl_ver "Save Max Version:" align:#left across:2 offset:[0,3]
			dropdownlist ddl_version "" items:#("Current", "2024", "2023", "2022", "2021") width:154 align:#right
		)
		group "Stats Overview"
		(
			label lbl_stat_total "Assets: 0 / 0  |  Textures: 0/0" align:#left offset:[4,0]
			button btn_refresh "REFRESH ASSET CACHE" width:232 height:20 align:#center tooltip:"Keyboard: Alt+R"
		)
		button btn_run "COLLECT ASSETS" width:118 height:32 align:#left across:2 offset:[4,4]
		button btn_archive "ZIP (.ZIP)" width:118 height:32 align:#right offset:[-4,4]
		button btn_stop "STOP PROCESS" width:232 height:32 align:#center offset:[0,-40] visible:false
		
		on rdo_location changed state do (et_customPath.enabled = (state == 2); btn_pickPath.enabled = (state == 2); EasyAssetManagerUI.updatePreview())
		on cb_organize changed state do EasyAssetManagerUI.updatePreview()
		on btn_pickPath pressed do (local p = getSavePath(); if p!=undefined do (et_customPath.text = p; EasyAssetManagerUI.updatePreview()))
		on btn_run pressed do EasyAssetManagerUI.processAssets et_customPath.text (rdo_location.state==1) cb_organize.checked cb_relink.checked true false ddl_version.selected doMove:cb_moveFiles.checked
		on btn_archive pressed do (if rdo_location.state == 1 and maxFilePath == "" do (messageBox "Please save scene first."; return false); EasyAssetManagerUI.processAssets et_customPath.text (rdo_location.state==1) cb_organize.checked false true true ddl_version.selected)
		on btn_openFolder pressed do (
			local targetPath = undefined
			if rdo_location.state == 1 then (if maxFilePath == "" do (messageBox "Please save scene first."; return false); targetPath = pathConfig.appendPath maxFilePath "Assets")
			else targetPath = et_customPath.text
			if doesDirectoryExist targetPath then shellLaunch "explorer.exe" ("\"" + targetPath + "\"")
			else messageBox ("Output folder does not exist:\n" + targetPath)
		)
		on btn_refresh pressed do EasyAssetManagerUI.refreshAssetStats()
		on btn_stop pressed do EasyAssetManagerUI.abortProcess = true
	)

	rollout rol_missing "2. MISSING ASSETS"
	(
		checkbutton ckb_filter_tex "TEX" width:32 height:14 across:4 checked:true align:#left offset:[4,0]
		checkbutton ckb_filter_proxy "PRX" width:32 height:14 checked:true align:#left offset:[-4,0]
		checkbutton ckb_filter_ies "IES" width:32 height:14 checked:true align:#left offset:[-12,0]
		checkbutton ckb_filter_misc "MSC" width:32 height:14 checked:true align:#left offset:[-20,0]
		
		dotNetControl lv_missing "System.Windows.Forms.ListView" width:240 height:160 align:#center
		
		on ckb_filter_tex changed state do EasyAssetManagerUI.refreshAssetStats()
		on ckb_filter_proxy changed state do EasyAssetManagerUI.refreshAssetStats()
		on ckb_filter_ies changed state do EasyAssetManagerUI.refreshAssetStats()
		on ckb_filter_misc changed state do EasyAssetManagerUI.refreshAssetStats()
		
		on lv_missing MouseUp arg do EasyAssetManagerUI.lv_missing_MouseUp arg
		on lv_missing DoubleClick arg do EasyAssetManagerUI.lv_missing_DoubleClick arg
	)

	rollout rol_relink "3. SMART RELINK"
	(
		label lbl_search_title "Smart Search Paths (Drag & Drop):" align:#left offset:[4,0]
		dotNetControl lb_searchPaths "System.Windows.Forms.ListBox" width:240 height:64 align:#center
		
		button btn_addPath "ADD" width:52 height:20 across:3 align:#left offset:[4,0]
		button btn_remPath "DEL" width:52 height:20 align:#center
		button btn_clearPath "CLEAR" width:52 height:20 align:#right offset:[-4,0]
		
		on rol_relink open do (
			lb_searchPaths.AllowDrop = true
			lb_searchPaths.BackColor = (dotNetClass "System.Drawing.Color").FromArgb 240 240 240
		)
		
		on lb_searchPaths DragEnter arg do (
			if arg.Data.GetDataPresent (dotNetClass "System.Windows.Forms.DataFormats").FileDrop then arg.Effect = arg.AllowedEffect.Copy
			else arg.Effect = (dotNetClass "System.Windows.Forms.DragDropEffects").None
		)
		
		on lb_searchPaths DragDrop arg do (
			local files = arg.Data.GetData (dotNetClass "System.Windows.Forms.DataFormats").FileDrop
			for f in files where doesDirectoryExist f do (
				local exists = false
				for i = 0 to lb_searchPaths.Items.Count-1 where (toLower (lb_searchPaths.Items.Item[i] as string)) == (toLower f) do exists = true
				if not exists do lb_searchPaths.Items.Add f
			)
			EasyAssetManagerUI.saveSettings()
		)
		checkbox chk_rec "Recursive Search" checked:true align:#left offset:[8,4]
		checkbox chk_scene "Search in Scene Dir" checked:true align:#left offset:[8,0]
		checkbox chk_ignoreExt "Ignore Extension" checked:false align:#left offset:[8,0] tooltip:"Match 'file.png' to 'file.jpg'"
		checkbox chk_fuzzy "Fuzzy Search" checked:false align:#left offset:[8,0] tooltip:"Match similar names (slow)"
		button btn_findRelink "START SEARCH & RELINK" width:232 height:28 align:#center offset:[0,8] 
		
		on btn_addPath pressed do (local p = getSavePath caption:"Select Search Directory"; if p != undefined do (lb_searchPaths.Items.Add p; EasyAssetManagerUI.saveSettings()))
		on btn_remPath pressed do (if lb_searchPaths.SelectedIndex >= 0 do (lb_searchPaths.Items.RemoveAt lb_searchPaths.SelectedIndex; EasyAssetManagerUI.saveSettings()))
		on btn_clearPath pressed do (lb_searchPaths.Items.Clear(); EasyAssetManagerUI.saveSettings())
		on btn_findRelink pressed do EasyAssetManagerUI.searchAndRelink()
	)

	rollout rol_tools "4. UTILITIES"
	(
		button btn_cleanup "AUTO-CLEAN UNUSED ASSETS" width:232 height:24 align:#center offset:[0,4]
		button btn_consolidate "CONSOLIDATE DUPLICATES" width:232 height:24 align:#center
		
		button btn_toUNC "TO UNC" width:113 height:24 across:2 align:#left offset:[4,0]
		button btn_toDrive "TO DRIVE" width:113 height:24 align:#right offset:[-4,0]
		
		button btn_strip "STRIP ALL PATHS" width:232 height:20 align:#center offset:[0,8]
		button btn_export "EXPORT ASSET REPORT" width:232 height:20 align:#center
		
		on btn_cleanup pressed do EasyAssetManagerUI.cleanupUnusedAssets()
		on btn_consolidate pressed do if queryBox "Consolidate assets with same filenames into single references?" do EasyAssetManagerUI.consolidateDuplicates()
		on btn_toUNC pressed do if queryBox "Convert all mapped drive paths (G:\...) to network UNC paths (\\SERVER\...)?" do EasyAssetManagerUI.togglePathsToUNC()
		on btn_toDrive pressed do if queryBox "Convert all UNC paths to their equivalent mapped drive letters?" do EasyAssetManagerUI.togglePathsToDrive()
		on btn_strip pressed do if queryBox "Are you sure you want to strip all asset paths?" do EasyAssetManagerUI.stripAllPaths()
		on btn_export pressed do EasyAssetManagerUI.exportAssetReport()
	)

	createDialog EasyAssetManagerUI width:272 height:730 style:#(#style_titlebar, #style_border, #style_sysmenu, #style_resizing) minSize:[240, 400]
)