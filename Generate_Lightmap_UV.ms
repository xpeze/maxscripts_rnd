macroScript GenerateLightmapUV category:"VoidScripts" toolTip:"Generate and Save Lightmap UV"
(
    -- =================================================================================
    -- UI
    -- =================================================================================
    rollout lightmapDialog "Lightmap UV Generator" width:260
    (
        -- HEADER
        group "  Configuration  "
        (
            checkbox chkFromCh1 "Initial: Copy from Channel 1" checked:true tooltip:"If ON: Copies UVs from Channel 1 to 2 before processing.\nIf OFF: Uses existing Channel 2 data (or empty)."
            checkbox chkCollapse "Action: Collapse Stack" checked:true tooltip:"Collapses the modifier stack to Editable Poly after processing."
            
            label lbSpc "--------------------------------------------------" align:#center enabled:false
        )
        
        group "  Core Actions  "
        (
            button btnGenerate "GENERATE UNIFOLD" width:220 height:35 tooltip:"Unfold3D Algorithm\nAngle: 45 | Spacing: 0.002"
            label lblGenInfo "Method: Unfold3D (45°)" align:#center offset:[0,-5] style_sunkenedge:false enabled:false
            
            label separator1 "" height:5
            
            button btnPack "RECURSIVE PACK" width:220 height:35 tooltip:"Recursive Packing\nSpacing: 0.001 | Rotate | Normalize"
            label lblPackInfo "Method: Recursive (0.001)" align:#center offset:[0,-5] enabled:false
        )
        
        group "  Check / View  "
        (
            button btnInspect "Inspect Channel 2" width:220 height:30 tooltip:"Adds an Unwrap modifier to the selection on Channel 2 and opens the Editor."
        )
        
        progressBar pbProcess "Progress" width:220 height:10 color:green offset:[0,10] value:0
        
        button btnClose "Close" width:220 height:25 offset:[0,5]
        
        -- =================================================================================
        -- LOGIC
        -- =================================================================================
        
        fn prepareChannel obj =
        (
            if chkFromCh1.checked then
            (
                channelInfo.CopyChannel obj 3 1
                channelInfo.PasteChannel obj 3 2
                format "  > Copied Ch1 to Ch2\n"
            )
            else
            (
                format "  > Using existing Ch2 (or empty)\n"
            )
        )

        on btnGenerate pressed do
        (
            local sel = selection as array
            local count = sel.count
            if count == 0 do (messagebox "Select objects!" title:"Warning"; return false)
            if not (isStruct ::ns_uvtools) do (messagebox "Start UV Tools first!" title:"Error"; return false)
            
            pbProcess.value = 0
            
            undo "UV Generate" on
            (
                for i = 1 to count do
                (
                    local obj = sel[i]
                    if isValidNode obj then
                    (
                        try
                        (
                            format "Generating (%/%): %\n" i count obj.name
                            select obj
                            prepareChannel obj
                            
                            ::ns_uvtools.UnwrapModAdd chan:2 forceFaceMode:on
                            ::ns_uvtools.Unw_Unfold3d resetpeel:on uvsize:1000 iter:2 pack:on border:on flip:on mapsize:1024 room:0.002
                            
                            if chkCollapse.checked do ::ns_uvtools.ModifierCollapse topoly:on
                        )
                        catch 
                        (
                            format "Error processing %: %\n" obj.name (getCurrentException())
                        )
                    )
                    
                    pbProcess.value = (100.0 * i / count)
                )
            )
            print "Generate Done."
            pbProcess.value = 0 
        )

        on btnPack pressed do
        (
            local sel = selection as array
            local count = sel.count
            if count == 0 do (messagebox "Select objects!" title:"Warning"; return false)
            if not (isStruct ::ns_uvtools) do (messagebox "Start UV Tools first!" title:"Error"; return false)
            
            pbProcess.value = 0
            
            undo "UV Pack" on
            (
                for i = 1 to count do
                (
                    local obj = sel[i]
                    if isValidNode obj then
                    (
                        try
                        (
                            format "Packing (%/%): %\n" i count obj.name
                            select obj
                            prepareChannel obj
                            
                            ::ns_uvtools.UnwrapModAdd chan:2 forceFaceMode:on
                            
                            -- Recursive Pack (0.001)
                            ::ns_uvtools.Unw_Pack method:0 byobject:false spacing:0.001 fit:on rot:on fillholes:on norm:on
                            
                            if chkCollapse.checked do ::ns_uvtools.ModifierCollapse topoly:on
                        )
                        catch
                        (
                            format "Error processing %: %\n" obj.name (getCurrentException())
                        )
                    )
                    
                    pbProcess.value = (100.0 * i / count)
                )
            )
            print "Pack Done."
            pbProcess.value = 0 
        )
        
        on btnInspect pressed do
        (
            if selection.count == 0 do (messagebox "Select objects!" title:"Warning"; return false)
            if not (isStruct ::ns_uvtools) do (messagebox "Start UV Tools first!" title:"Error"; return false)
            
             try
            (
                max modify mode 
                
                local uvMod = Unwrap_UVW()
                modPanel.addModToSelection uvMod ui:on
                modPanel.setCurrentObject uvMod
                
                -- DIALOG SUPPRESSION LOGIC
                -- "Are you sure you want to reset?" -> Click Yes
                
                local confirmReset = fn confirmReset =
                (
                    local hwnd = DialogMonitorOPS.GetWindowHandle()
                    local title = UIAccessor.GetWindowText hwnd
                    if (title == "Unwrap UVW") do
                    (
                        UIAccessor.PressButtonByName hwnd "Yes"
                    )
                    true
                )
                
                DialogMonitorOPS.RegisterNotification confirmReset id:#CheckUVReset
                DialogMonitorOPS.Enabled = true
                
                -- Trigger Channel Switch (This causes the popup)
                try (
                    ::ns_uvtools.Unw_SetMapChannel chan:2 uvreset:on
                )
                catch (format "UVTools SetChannel Error: %\n" (getCurrentException()))
                
                -- Cleanup Monitor
                DialogMonitorOPS.Enabled = false
                DialogMonitorOPS.UnRegisterNotification id:#CheckUVReset
                
                -- Open Editor
                uvMod.edit()
            )
            catch 
            (
                -- Ensure monitor is off if error happens
                DialogMonitorOPS.Enabled = false
                DialogMonitorOPS.UnRegisterNotification id:#CheckUVReset
                
                format "Inspect Error: %\n" (getCurrentException())
                messagebox "Error opening Inspector.\nCheck Listener for details." title:"Error"
            )
            
            print "Inspect Opened."
        )
        
        on btnClose pressed do destroyDialog lightmapDialog
    )
    
    on execute do
    (
        createDialog lightmapDialog
    )
)
