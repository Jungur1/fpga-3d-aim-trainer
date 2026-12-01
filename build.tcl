# =============================================================================
# Vivado build script for the FPGA aim trainer (xc7s75fgga484-1)
#
#   Vivado Tcl console:   cd C:/fpga/aim_trainer ; source build.tcl
#   Batch, bitstream:     vivado -mode batch -source build.tcl
#   Batch, project only:  vivado -mode batch -source build.tcl -tclargs project
#
# NOTE: Vivado misbehaves with non-ASCII paths. Copy this folder to an
#       ASCII-only path such as C:/fpga/aim_trainer before running.
# =============================================================================
set root [file normalize [file dirname [info script]]]
set mode [expr {[llength $argv] > 0 ? [lindex $argv 0] : "all"}]
set proj aim_trainer

create_project $proj $root/vivado -part xc7s75fgga484-1 -force

add_files -norecurse [glob $root/rtl/*.v]
add_files -fileset constrs_1 -norecurse $root/constr/aim_top.xdc
set_property top aim_top [current_fileset]

# Vivado simulator: renders 80 lines through the real pipeline -> sim/pixels.txt
add_files -fileset sim_1 -norecurse [list $root/sim/tb_frame.v $root/sim/tb_vivado.v]
set_property top tb_vivado [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]

update_compile_order -fileset sources_1

if {$mode eq "project"} {
    puts "Project created: $root/vivado/$proj.xpr"
    return
}

launch_runs synth_1 -jobs 4
wait_on_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

open_run impl_1
report_utilization    -file $root/vivado/utilization.txt
report_timing_summary -file $root/vivado/timing.txt
set bit [glob -nocomplain $root/vivado/$proj.runs/impl_1/*.bit]
puts "Bitstream: $bit"
