macroScript GenerateLightmapUV category:"VoidScripts" toolTip:"Generate and Save Lightmap UV"
(
    rollout lightmapDialog "Lightmap UV Generator"
    (
        label lblChannel "Target Channel: 2"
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
                                -- Add unwrap modifier on channel 2
                                ::ns_uvtools.UnwrapModAdd chan:2 forceFaceMode:on
                                
                                -- Flatten mapping
                                ::ns_uvtools.Unw_MapFlatten mode:0 ang:60 spac:0.01 norm:on rot:on fill:on uvSize:1000 keepPosition:off
                                
                                -- Pack in tile with linear method
                                ::ns_uvtools.Unw_Pack method:1 byobject:false spacing:0.01 fit:on rot:off fillholes:off norm:on
                            )
                            catch
                            (
                                format "Error processing %: %\n" obj.name (getCurrentException())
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
