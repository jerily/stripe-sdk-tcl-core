#!/usr/bin/env tclsh9.1
package require stripe-sdk-tcl-core 0.1.0

# Receive one CGI delivery, verify it, then log the authenticated snapshot event.
proc webhook {} {
    global env
    if {$env(REQUEST_METHOD) ne "POST"} {return "405 Method Not Allowed"}
    if {![info exists env(STRIPE_WEBHOOK_SECRET)] || $env(STRIPE_WEBHOOK_SECRET) eq ""} {
        return "500 Internal Server Error"
    }
    if {![info exists env(HTTP_STRIPE_SIGNATURE)] || ![info exists env(CONTENT_LENGTH)] ||
        ![regexp {^(0|[1-9][0-9]*)$} $env(CONTENT_LENGTH)]} {
        return "400 Bad Request"
    }
    chan configure stdin -translation binary
    set body [read stdin $env(CONTENT_LENGTH)]
    if {[string length $body] != $env(CONTENT_LENGTH)} {return "400 Bad Request"}
    try {
        set event [::stripe::construct_event $body $env(HTTP_STRIPE_SIGNATURE) $env(STRIPE_WEBHOOK_SECRET)]
    } trap {STRIPE WEBHOOK} {} {
        return "400 Bad Request"
    }
    puts stderr "Received [dict get $event type] ([dict get $event id])"
    return "200 OK"
}

set status [webhook]
chan configure stdout -translation crlf
puts "Status: $status"
if {$status eq "405 Method Not Allowed"} {puts "Allow: POST"}
puts "Content-Type: text/plain"
puts ""
puts $status
