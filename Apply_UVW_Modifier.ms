macroScript ApplyUVWModifier category:"VoidScripts" toolTip:"Apply UVW Modifier 100cm Box"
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
                local uvwMod = Uvwmap()
                uvwMod.maptype = 4
                uvwMod.length = 100
                uvwMod.width = 100
                uvwMod.height = 100
                addModifier obj uvwMod
            )
        )
    )
)
