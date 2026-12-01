# Programs the board over JTAG with the bitstream produced by build.tcl.
#   Vivado Tcl console:  source program.tcl
#   Batch:               vivado -mode batch -source program.tcl
set root [file normalize [file dirname [info script]]]
set bit  [lindex [glob $root/vivado/aim_trainer.runs/impl_1/*.bit] 0]

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set dev [lindex [get_hw_devices xc7s75*] 0]
current_hw_device $dev
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
puts "Programmed $dev with $bit"
