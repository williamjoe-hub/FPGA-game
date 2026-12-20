# In the Vivado Tcl Console: source {C:/path/to/fpga-lab8/scripts/create_vivado.tcl}
# In batch: vivado -mode batch -source scripts/create_vivado.tcl -tclargs 100t build
set root [file normalize [file join [file dirname [info script]] ..]]
set variant 100t
set action project
if {[info exists argc] && $argc > 0} {set variant [lindex $argv 0]}
if {[info exists argc] && $argc > 1} {set action [lindex $argv 1]}
switch -- $variant {
    100t {set part xc7a100tcsg324-1}
    50t {set part xc7a50tcsg324-1}
    default {error "Use 100t or 50t"}
}
if {$action ni {project build}} {error "Use project or build"}
set project_name riot_nexys_a7_${variant}
set project_dir [file join $root build vivado-${variant}]
create_project $project_name $project_dir -part $part
add_files -norecurse [glob -directory [file join $root rtl] *.v]
set roms [glob -directory [file join $root rtl] *.mem]
add_files -norecurse $roms
set_property file_type {Memory Initialization Files} [get_files $roms]
add_files -fileset constrs_1 -norecurse [file join $root constraints nexys_a7.xdc]
add_files -fileset sim_1 -norecurse [glob -directory [file join $root sim] *.v]
set_property top nexys_riot [get_filesets sources_1]
set_property top core_tb [get_filesets sim_1]
update_compile_order -fileset sources_1
if {$action eq "build"} {
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
    if {![string match "*write_bitstream Complete*" [get_property STATUS [get_runs impl_1]]]} {
        error "Vivado failed to generate the bitstream. See the implementation log."
    }
    open_run impl_1
    report_timing_summary -file [file join $project_dir timing.rpt]
    set paths [get_timing_paths -max_paths 1 -setup]
    if {![llength $paths] || [get_property SLACK [lindex $paths 0]] < 0} {
        error "The design did not meet 100 MHz timing. See timing.rpt."
    }
    set src [file join [get_property DIRECTORY [get_runs impl_1]] nexys_riot.bit]
    file copy -force $src [file join $project_dir ${project_name}.bit]
}
puts "Project: [file join $project_dir ${project_name}.xpr]"
