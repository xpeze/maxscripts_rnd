macroScript ApplyUVWModifierAdvanced category:"VoidScripts" toolTip:"Apply UVW Modifier with Options"
(
    local dialogWindow
    
    rollout uvwDialog "UVW Mapping Settings"
    (
        -- Mapping Type Selection
        group "Mapping Type"
        (
            radiobuttons mappingType labels:#("Planar", "Cylindrical", "Spherical", "Box") default:4
        )
        
        -- Mapping Channel
        group "Mapping Channel"
        (
            spinner spnChannel "Channel:" range:[1, 99, 1] type:#integer
        )
        
        -- Dimensions
        group "Dimensions (cm)"
        (
            checkbox chkUniform "Lock Size" checked:true
            spinner spnSize "Size:" range:[1, 10000, 100] type:#float enabled:true
            spinner spnLength "Length:" range:[1, 10000, 100] type:#float enabled:false
            spinner spnWidth "Width:" range:[1, 10000, 100] type:#float enabled:false
            spinner spnHeight "Height:" range:[1, 10000, 100] type:#float enabled:false
        )
        
        -- Preset Button
        button btn100cm "100cm Box" width:200
        
        -- Apply Button
        button btnApply "Apply to Selection" width:200 height:30
        button btnCancel "Cancel" width:200
        
        on chkUniform changed state do
        (
            spnSize.enabled = state
            spnLength.enabled = not state
            spnWidth.enabled = not state
            spnHeight.enabled = not state
            
            if state then
            (
                spnLength.value = spnSize.value
                spnWidth.value = spnSize.value
                spnHeight.value = spnSize.value
            )
        )
        
        on spnSize changed val do
        (
            if chkUniform.checked then
            (
                spnLength.value = val
                spnWidth.value = val
                spnHeight.value = val
            )
        )
        
        on btn100cm pressed do
        (
            chkUniform.checked = true
            spnSize.value = 100
        )
        
        on btnPreset1 pressed do
        (
            mappingType.state = 4
            spnLength.value = 100
            spnWidth.value = 100
            spnHeight.value = 100
        )
        
        on btnPreset2 pressed do
        (
            mappingType.state = 4
            spnLength.value = 200
            spnWidth.value = 200
            spnHeight.value = 200
        )
        
        on btnPreset3 pressed do
        (
            mappingType.state = 4
            spnLength.value = 50
            spnWidth.value = 50
            spnHeight.value = 50
        )
        
        on btnApply pressed do
        (
            if selection.count == 0 then
            (
                messagebox "Please select at least one object." title:"No Selection"
            )
            else
            (
                undo on
                (
                    for obj in selection do
                    (
                        if obj != undefined then
                        (
                            local uvwMod = Uvwmap()
                            uvwMod.maptype = mappingType.state
                            uvwMod.mapChannel = spnChannel.value
                            uvwMod.length = spnLength.value
                            uvwMod.width = spnWidth.value
                            uvwMod.height = spnHeight.value
                            
                            addModifier obj uvwMod
                        )
                    )
                    format "UVW Modifier applied to % object(s).\n" selection.count
                )
                destroyDialog uvwDialog
            )
        )
        
        on btnCancel pressed do
        (
            destroyDialog uvwDialog
        )
    )
    
    if selection.count > 0 then
    (
        createDialog uvwDialog autosize:true
    )
    else
    (
        messagebox "Please select at least one object." title:"No Selection"
    )
)
