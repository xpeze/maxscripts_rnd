macroScript GenerateLightmapUV category:"VoidScripts" toolTip:"Generate and Save Lightmap UV"
(
    rollout lightmapDialog "Lightmap UV Generator"
    (
        label lblChannel "Lightmap UV Channel: 2"
        button btnApply "Generate Lightmap UV" width:200 height:30
        button btnCancel "Cancel" width:200
        
        on btnApply pressed do
        (
            if selection.count == 0 then
            (
                messagebox "Please select at least one object." title:"No Selection"
            )
            else if not (isStruct ::ns_uvtools) then
            (
                messagebox "UV Tools is not loaded\nPlease install HQDetails UV Tools" title:"Error"
            )
            else
            (
                undo on
                (
                    for obj in selection do
                    (
                        if obj != undefined then
                        (
                            try
                            (
                                format "=== Processing: % ===\n" obj.name
                                
                                -- Step 1: Add Unwrap modifier on channel 1
                                format "Step 1: Adding Unwrap modifier on channel 1\n"
                                ::ns_uvtools.UnwrapModAdd chan:1 forceFaceMode:on
                                
                                local unwrap = obj.modifiers[#Unwrap_UVW]
                                if unwrap != undefined then
                                (
                                    format "Step 2: Unwrap modifier added successfully\n"
                                    
                                    -- Step 3: Copy channel 1 to channel 2 efficiently
                                    format "Step 3: Copying UV data from channel 1 to channel 2\n"
                                    
                                    -- Get all map vertices from channel 1
                                    local numMapVerts = polyOp.getNumMapVerts obj 1
                                    format "Step 4: Total map vertices in channel 1: %\n" numMapVerts
                                    
                                    -- Ensure channel 2 exists and copy all UVs at once
                                    local mapVerts = #()
                                    for v = 1 to numMapVerts do
                                    (
                                        append mapVerts (polyOp.getMapVert obj 1 v)
                                    )
                                    
                                    format "Step 5: Setting % map vertices to channel 2\n" mapVerts.count
                                    for v = 1 to mapVerts.count do
                                    (
                                        polyOp.setMapVert obj 2 v mapVerts[v]
                                    )
                                    
                                    format "Step 6: UV data copied to channel 2 successfully\n"
                                )
                                else
                                (
                                    format "ERROR: Unwrap modifier not found\n"
                                )
                            )
                            catch
                            (
                                format "ERROR processing %: %\n" obj.name (getCurrentException())
                            )
                        )
                    )
                )
                
                destroyDialog lightmapDialog
            )
        )
        
        on btnCancel pressed do
        (
            destroyDialog lightmapDialog
        )
    )
    
    if selection.count > 0 then
    (
        createDialog lightmapDialog autosize:true
    )
    else
    (
        messagebox "Please select at least one object." title:"No Selection"
    )
)
