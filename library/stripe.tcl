package require Tcl 9.1
package require trequests 1.3.0
package require tjson 1.0.30
package require thashlib 0.1.1

namespace eval ::stripe {}
source [file join [file dirname [info script]] routes.tcl]
source [file join [file dirname [info script]] webhook.tcl]

# Merge named options while rejecting unknown names and missing values.
proc ::stripe::options {defaults args} {
    if {[llength $args] % 2} {error "expected option/value pairs"}
    foreach {name value} $args {
        if {![dict exists $defaults $name]} {error "unknown option \"$name\""}
        dict set defaults $name $value
    }
    return $defaults
}

# Encode one path segment or form component using its UTF-8 bytes.
proc ::stripe::urlencode {value} {
    binary scan [encoding convertto utf-8 $value] cu* bytes
    set encoded ""
    foreach byte $bytes {
        set char [format %c $byte]
        if {[regexp {^[A-Za-z0-9._~-]$} $char]} {
            append encoded $char
        } else {
            append encoded [format %%%02X $byte]
        }
    }
    return $encoded
}

# Preserve repeated keys and explicit empty values in a Stripe form.
proc ::stripe::form {params} {
    if {[llength $params] % 2} {error "-params expects key/value pairs"}
    set fields {}
    foreach {key value} $params {
        lappend fields "[urlencode $key]=[urlencode $value]"
    }
    return [join $fields &]
}

# Encode claimable sandbox parameters using the JSON types expected by Stripe v2.
proc ::stripe::sandbox_json {action params} {
    set fields {}
    dict for {name value} $params {
        switch -- $name {
            channel {dict set fields $name [list S $value]}
            enable_mcp_access {
                if {![string is boolean -strict $value]} {error "enable_mcp_access expects a boolean"}
                dict set fields $name [list BOOL $value]
            }
            prefill - onboarding_link_details {
                set nested {}
                dict for {key text} $value {
                    dict set nested $key [list S $text]
                }
                if {$action eq "renew_onboarding_link" && $name eq "onboarding_link_details"
                    && [dict exists $value return_url] && [dict get $value return_url] eq ""} {
                    dict set nested return_url {N null}
                }
                dict set fields $name [list M $nested]
            }
            default {error "unknown claimable sandbox parameter \"$name\""}
        }
    }
    return [::tjson::typed_to_json [list M $fields]]
}

# Reject control characters before handing a header value to libcurl.
proc ::stripe::header_value {value} {
    if {[regexp {[[:cntrl:]]} $value]} {error "invalid HTTP header value"}
    return $value
}

# Decode exactly one UTF-8 JSON object into a Tcl dictionary.
proc ::stripe::decode_object {bytes} {
    set json [encoding convertfrom -profile strict utf-8 $bytes]
    set typed [::tjson::json_to_typed $json]
    if {[lindex $typed 0] ne "M"} {error "expected a JSON object"}
    return [::tjson::typed_to_simple $typed]
}

# Return a Stripe result or raise a Tcl error with HTTP and Stripe details.
proc ::stripe::result {response} {
    if {[$response state] eq "error"} {
        return -code error -errorcode {STRIPE TRANSPORT} [$response error]
    }
    set status [$response status_code]
    set requestId ""
    foreach {name value} [$response headers] {
        if {[string equal -nocase $name Request-Id]} {set requestId $value; break}
    }
    set valid [expr {![catch {decode_object [$response content]} object]}]
    if {$status >= 200 && $status < 300} {
        if {$valid} {return $object}
        return -code error -errorcode [list STRIPE RESPONSE $status $requestId] \
            "Stripe returned an invalid JSON object (HTTP $status)"
    }
    set details {}
    if {$valid && [dict exists $object error] && ![catch {dict size [dict get $object error]}]} {
        set details [dict get $object error]
    }
    set message [dict getdef $details message "Stripe request failed (HTTP $status)"]
    set code [list STRIPE HTTP $status $requestId [dict getdef $details type ""] [dict getdef $details code ""]]
    return -code error -errorcode $code -stripe_error $details $message
}

oo::class create ::stripe::Client {
    variable session baseUrl sandboxUrl sandboxVersion

    # Configure one reusable HTTPS session with the caller's secret API key.
    constructor {args} {
        set config [::stripe::options {
            -api_key {} -base_url https://api.stripe.com/v1 -api_version 2026-09-30.endive
            -timeout 80000 -timeout_connect 10000 -cafile {}
        } {*}$args]
        set key [dict get $config -api_key]
        if {$key eq "" && [info exists ::env(STRIPE_API_KEY)]} {set key $::env(STRIPE_API_KEY)}
        if {$key eq ""} {error "provide -api_key or set STRIPE_API_KEY"}
        set baseUrl [string trimright [dict get $config -base_url] /]
        if {![regexp {^https://[^/?#]+(/[^?#]*)?$} $baseUrl] &&
            ![regexp {^http://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?(/[^?#]*)?$} $baseUrl]} {
            error "-base_url requires HTTPS or a loopback HTTP URL"
        }
        regexp {^(https?://[^/]+)(.*)$} $baseUrl -> origin path
        set sandboxUrl "$origin[regsub {/v1$} $path {}]/v2/core/claimable_sandboxes"
        set headers [list Authorization "Bearer [::stripe::header_value $key]"]
        set version [dict get $config -api_version]
        set sandboxVersion 2026-11-18.endive
        if {$version ne ""} {
            lappend headers Stripe-Version [::stripe::header_value $version]
            if {[dict exists $args -api_version]} {set sandboxVersion $version}
        }
        set options [list -accept json -headers $headers -allow_redirects false \
            -timeout [dict get $config -timeout] -timeout_connect [dict get $config -timeout_connect]]
        if {[dict get $config -cafile] ne ""} {lappend options -cafile [dict get $config -cafile]}
        set session [::trequests::session {*}$options]
    }

    # Close the HTTP session when its client is destroyed.
    destructor {
        if {[info exists session]} {$session destroy}
    }

    # Look up the approved actions for a resource, including subclass extensions.
    method Routes {resource} {
        return [dict get $::stripe::routes $resource]
    }

    # Resolve a resource action and consume its positional Stripe identifiers.
    method Dispatch {resource action args} {
        set routes [my Routes $resource]
        if {![dict exists $routes $action]} {
            error "unknown $resource action \"$action\": expected [join [dict keys $routes] {, }]"
        }
        lassign [dict get $routes $action] method suffix
        set sandbox [expr {$resource eq "claimable_sandboxes"}]
        set url [expr {$sandbox ? $sandboxUrl : "$baseUrl/$resource"}]
        foreach segment [split $suffix /] {
            if {[string index $segment 0] eq ":"} {
                set id [lindex $args 0]
                if {$id in {{} . .. -params -idempotency_key -stripe_account}} {
                    error "$resource $action requires a [string range $segment 1 end] ID"
                }
                set segment [::stripe::urlencode $id]
                set args [lrange $args 1 end]
            }
            append url / $segment
        }
        set options [::stripe::options {-params {} -idempotency_key {} -stripe_account {}} {*}$args]
        set params [dict get $options -params]
        if {$resource eq "setup_attempts" && [dict getdef $params setup_intent ""] eq ""} {
            error "setup_attempts list requires setup_intent in -params"
        }
        set headers {}
        if {$sandbox} {lappend headers Stripe-Version $sandboxVersion}
        if {[dict get $options -idempotency_key] ne ""} {
            if {$method ne "post"} {error "-idempotency_key requires a POST action"}
            lappend headers Idempotency-Key [::stripe::header_value [dict get $options -idempotency_key]]
        }
        if {[dict get $options -stripe_account] ne ""} {
            lappend headers Stripe-Account [::stripe::header_value [dict get $options -stripe_account]]
        }
        set requestOptions [list -headers $headers]
        if {$method ne "post"} {
            set query [::stripe::form $params]
            if {$query ne ""} {append url ? $query}
        } elseif {$sandbox} {
            set json [::stripe::sandbox_json $action $params]
            lappend requestOptions -content_type application/json -data_binary [encoding convertto utf-8 $json]
        } else {
            lappend requestOptions -content_type application/x-www-form-urlencoded -data [::stripe::form $params]
        }
        set response [$session $method $url {*}$requestOptions]
        try {
            return [::stripe::result $response]
        } finally {
            $response destroy
        }
    }
}

# Expose each resource as a client method with its own allowlisted actions.
namespace eval ::stripe {
    foreach resource [dict keys $routes] {
        oo::define Client forward $resource my Dispatch $resource
    }
    unset resource
}
package provide stripe-sdk-tcl-core 0.1.2
