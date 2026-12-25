# Authenticate a Stripe v1 snapshot delivery before decoding the original body bytes.
proc ::stripe::construct_event {rawBody signature endpointSecret {tolerance 300}} {
    if {$endpointSecret eq ""} {error "a webhook endpoint signing secret is required"}
    if {![string is integer -strict $tolerance] || $tolerance <= 0} {
        error "webhook tolerance must be a positive number of seconds"
    }
    set timestamp ""
    set signatures {}
    foreach part [split $signature ,] {
        set part [string trim $part]
        if {[string match t=* $part]} {
            if {$timestamp ne "" || ![regexp {^t=([1-9][0-9]{0,15})$} $part -> timestamp]} {
                return -code error -errorcode {STRIPE WEBHOOK SIGNATURE} "invalid Stripe signature timestamp"
            }
        } elseif {[regexp {^v1=([0-9a-fA-F]{64})$} $part -> mac]} {
            lappend signatures $mac
        }
    }
    if {$timestamp eq "" || ![llength $signatures]} {
        return -code error -errorcode {STRIPE WEBHOOK SIGNATURE} "missing Stripe timestamp or v1 signature"
    }
    set signed [binary format a*a* "$timestamp." $rawBody]
    set expected [::thashlib::hmac_sha256 [encoding convertto utf-8 $endpointSecret] $signed]
    set matched 0
    foreach candidate $signatures {
        if {[::thashlib::constant_time_equal $expected [binary decode hex $candidate]]} {set matched 1}
    }
    if {!$matched} {
        return -code error -errorcode {STRIPE WEBHOOK SIGNATURE} "Stripe webhook signature mismatch"
    }
    if {abs([clock seconds] - $timestamp) > $tolerance} {
        return -code error -errorcode {STRIPE WEBHOOK TIMESTAMP} "Stripe webhook timestamp outside tolerance"
    }
    if {[catch {decode_object $rawBody} event] || [dict getdef $event object ""] ne "event" ||
        [dict getdef $event id ""] eq "" || [dict getdef $event type ""] eq ""} {
        return -code error -errorcode {STRIPE WEBHOOK PAYLOAD} "expected a Stripe v1 webhook event"
    }
    return $event
}
