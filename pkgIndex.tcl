if {[package vsatisfies [package provide Tcl] 9.1]} {
    package ifneeded stripe-sdk-tcl-core 0.1.1 [list source [file join $dir library stripe.tcl]]
}
