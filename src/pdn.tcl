# LibreLane's pdn_cfg.tcl (scripts/openroad/common) without the macro grid: Tiny Tapeout's
# straps run over the gain-cell macro and land on its own metal4 stripes.
# Copyright 2025 LibreLane Contributors
#
# Adapted from OpenLane
#
# Copyright 2020-2022 Efabless Corporation
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

source $::env(SCRIPTS_DIR)/openroad/common/io.tcl
source $::env(SCRIPTS_DIR)/openroad/common/set_global_connections.tcl
set_global_connections

set secondary []
foreach vdd $::env(VDD_NETS) gnd $::env(GND_NETS) {
    if { $vdd != $::env(VDD_NET)} {
        lappend secondary $vdd

        set db_net [[ord::get_db_block] findNet $vdd]
        if {$db_net == "NULL"} {
            set net [odb::dbNet_create [ord::get_db_block] $vdd]
            $net setSpecial
            $net setSigType "POWER"
        }
    }

    if { $gnd != $::env(GND_NET)} {
        lappend secondary $gnd

        set db_net [[ord::get_db_block] findNet $gnd]
        if {$db_net == "NULL"} {
            set net [odb::dbNet_create [ord::get_db_block] $gnd]
            $net setSpecial
            $net setSigType "GROUND"
        }
    }
}

set_voltage_domain -name CORE -power $::env(VDD_NET) -ground $::env(GND_NET) \
    -secondary_power $secondary



if { $::env(PDN_MULTILAYER) == 1 } {

    set arg_list [list]
    if { $::env(PDN_ENABLE_PINS) } {
        lappend arg_list -pins "$::env(PDN_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
    }

    define_pdn_grid \
        -name stdcell_grid \
        -starts_with POWER \
        -voltage_domain CORE \
        {*}$arg_list

    set arg_list [list]
    append_if_equals arg_list PDN_EXTEND_TO "core_ring" -extend_to_core_ring
    append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_VERTICAL_LAYER) \
        -width $::env(PDN_VWIDTH) \
        -pitch $::env(PDN_VPITCH) \
        -offset $::env(PDN_VOFFSET) \
        -spacing $::env(PDN_VSPACING) \
        -starts_with POWER \
        {*}$arg_list

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_HORIZONTAL_LAYER) \
        -width $::env(PDN_HWIDTH) \
        -pitch $::env(PDN_HPITCH) \
        -offset $::env(PDN_HOFFSET) \
        -spacing $::env(PDN_HSPACING) \
        -starts_with POWER \
        {*}$arg_list

    add_pdn_connect \
        -grid stdcell_grid \
        -layers "$::env(PDN_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
} else {

    set arg_list [list]
    if { $::env(PDN_ENABLE_PINS) } {
        lappend arg_list -pins "$::env(PDN_VERTICAL_LAYER)"
    }

    define_pdn_grid \
        -name stdcell_grid \
        -starts_with POWER \
        -voltage_domain CORE \
        {*}$arg_list

    set arg_list [list]
    append_if_equals arg_list PDN_EXTEND_TO "core_ring" -extend_to_core_ring
    append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_VERTICAL_LAYER) \
        -width $::env(PDN_VWIDTH) \
        -pitch $::env(PDN_VPITCH) \
        -offset $::env(PDN_VOFFSET) \
        -spacing $::env(PDN_VSPACING) \
        -starts_with POWER \
        {*}$arg_list
}

# Adds the standard cell rails if enabled.
if { $::env(PDN_ENABLE_RAILS) == 1 } {
    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_RAIL_LAYER) \
        -width $::env(PDN_RAIL_WIDTH) \
        -followpins

    add_pdn_connect \
        -grid stdcell_grid \
        -layers "$::env(PDN_RAIL_LAYER) $::env(PDN_VERTICAL_LAYER)"
}


# Adds the core ring if enabled.
if { $::env(PDN_CORE_RING) == 1 } {
    if { $::env(PDN_MULTILAYER) == 1 } {
        set arg_list [list]
        append_if_flag arg_list PDN_CORE_RING_ALLOW_OUT_OF_DIE -allow_out_of_die
        append_if_flag arg_list PDN_CORE_RING_CONNECT_TO_PADS -connect_to_pads
        append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

        set pdn_core_vertical_layer $::env(PDN_VERTICAL_LAYER)
        set pdn_core_horizontal_layer $::env(PDN_HORIZONTAL_LAYER)

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] } {
            set pdn_core_vertical_layer $::env(PDN_CORE_VERTICAL_LAYER)
        }

        if { [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            set pdn_core_horizontal_layer $::env(PDN_CORE_HORIZONTAL_LAYER)
        }

        add_pdn_ring \
            -grid stdcell_grid \
            -layers "$pdn_core_vertical_layer $pdn_core_horizontal_layer" \
            -widths "$::env(PDN_CORE_RING_VWIDTH) $::env(PDN_CORE_RING_HWIDTH)" \
            -spacings "$::env(PDN_CORE_RING_VSPACING) $::env(PDN_CORE_RING_HSPACING)" \
            -core_offset "$::env(PDN_CORE_RING_VOFFSET) $::env(PDN_CORE_RING_HOFFSET)" \
            {*}$arg_list

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
        }

        if { [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_HORIZONTAL_LAYER) $::env(PDN_VERTICAL_LAYER)"
        }

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] && [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_VERTICAL_LAYER) $::env(PDN_CORE_HORIZONTAL_LAYER)"
        }

    } else {
        throw APPLICATION "PDN_CORE_RING cannot be used when PDN_MULTILAYER is set to false."
    }
}



# gc_compiler: every vertical strap the full height, and one full-height pin each
rename pdngen gc_pdngen_
proc pdngen {args} {
    gc_pdngen_ {*}$args
    gc_full_height_straps
    gc_row_under_macros
}
proc gc_full_height_straps {} {
    set block [ord::get_db_block]
    set layer [[ord::get_db_tech] findLayer $::env(PDN_VERTICAL_LAYER)]
    foreach net_name [concat $::env(VDD_NETS) $::env(GND_NETS)] {
        set net [$block findNet $net_name]
        if { $net == "NULL" } { continue }
        set spans [dict create]
        set ylo 1000000000
        set yhi -1000000000
        foreach swire [$net getSWires] {
            foreach box [$swire getWires] {
                if { [$box isVia] || [$box getTechLayer] != $layer } { continue }
                set x1 [$box xMin]
                set x2 [$box xMax]
                set y1 [$box yMin]
                set y2 [$box yMax]
                if { $y2 - $y1 < 10000 } { continue }
                dict set spans "$x1 $x2" 1
                set ylo [expr {min($ylo, $y1)}]
                set yhi [expr {max($yhi, $y2)}]
            }
        }
        if { [dict size $spans] == 0 } { continue }
        set swire [lindex [$net getSWires] 0]
        foreach key [dict keys $spans] {
            lassign $key x1 x2
            odb::dbSBox_create $swire $layer $x1 $ylo $x2 $yhi STRIPE
        }
        set bterm [$block findBTerm $net_name]
        if { $bterm == "NULL" } { continue }
        foreach bpin [$bterm getBPins] { odb::dbBPin_destroy $bpin }
        foreach key [dict keys $spans] {
            lassign $key x1 x2
            set bpin [odb::dbBPin_create $bterm]
            odb::dbBox_create $bpin $layer $x1 $ylo $x2 $yhi
            $bpin setPlacementStatus FIRM
        }
        puts "\[INFO\] gc_compiler: $net_name: [dict size $spans] straps from $ylo to $yhi"
    }
}


# gc_compiler: a row under each macro's footprint, where no row is left
proc gc_row_under_macros {} {
    set block [ord::get_db_block]
    set rows [$block getRows]
    if { [llength $rows] == 0 } { return }
    set ref [lindex $rows 0]
    set site [$ref getSite]
    set sw [$site getWidth]
    set sh [$site getHeight]
    set core [$block getCoreArea]
    foreach inst [$block getInsts] {
        if { ![[$inst getMaster] isBlock] } { continue }
        set box [$inst getBBox]
        set y [$box yMin]
        set taken 0
        foreach row $rows {
            if { [[$row getBBox] yMin] == $y } { set taken 1 }
        }
        if { $taken } { continue }
        # sites inside the macro, on the core's site grid, and the orientation a row there has
        set x0 [expr {[$core xMin] + int(ceil(double([$box xMin] - [$core xMin]) / $sw)) * $sw}]
        set n [expr {([$box xMax] - $x0) / $sw}]
        set k [expr {([[$ref getBBox] yMin] - $y) / $sh}]
        set orient [$ref getOrient]
        if { $k % 2 } { set orient [expr {$orient eq "R0" ? "MX" : "R0"}] }
        odb::dbRow_create $block "ROW_gc_[$inst getName]" $site $x0 $y $orient HORIZONTAL $n $sw
        puts "\[INFO\] gc_compiler: a row under [$inst getName] at $y ($n sites from $x0)"
    }
}
