package require tcltest
namespace import ::tcltest::test
set root [file dirname [file dirname [file normalize [info script]]]]
set dir $root
source [file join $dir pkgIndex.tcl]
package require -exact stripe-sdk-tcl-core 0.1.2

set server [open [list | [info nameofexecutable] [file join $root tests http-server.tcl]] r+]
try {
    if {[gets $server port] < 0 || ![string is integer -strict $port]} {
        error "could not start the loopback HTTP fixture"
    }
    set client [::stripe::Client new -api_key sk_test_fixture -base_url http://127.0.0.1:$port/v1]
    source [file join $root tests client.test]
    source [file join $root tests sandboxes.test]
    source [file join $root tests webhook.test]
} finally {
    if {[info exists client]} {$client destroy}
    close $server write
    close $server
}
set failed $::tcltest::numTests(Failed)
::tcltest::cleanupTests
exit [expr {$failed != 0}]
