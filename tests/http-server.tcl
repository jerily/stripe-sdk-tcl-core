package require tjson 1.0.30

# Echo one request or serve a Stripe response fixture over a loopback connection.
proc serve {channel address port} {
    try {
        chan configure $channel -translation crlf -encoding ascii
        lassign [split [gets $channel]] method target
        set headers {}
        while {[gets $channel line] > 0} {
            set colon [string first : $line]
            dict set headers [string tolower [string range $line 0 $colon-1]] \
                [string trim [string range $line $colon+1 end]]
        }
        chan configure $channel -translation binary
        set body [read $channel [dict getdef $headers content-length 0]]
        if {[dict getdef $headers content-type {}] eq "application/json"} {
            set body [encoding convertfrom -profile strict utf-8 $body]
        }
        set status "200 OK"
        switch -glob -- $target {
            */pi_declined/confirm {
                set status "402 Payment Required"
                set json {{"error":{"type":"card_error","code":"card_declined","decline_code":"insufficient_funds","message":"Card declined","payment_intent":{"id":"pi_declined"}}}}
            }
            */evt_unavailable {
                set status "503 Service Unavailable"
                set json "upstream unavailable"
            }
            /v2/core/claimable_sandboxes/clmsbx_missing {
                set status "404 Not Found"
                set json {{"error":{"code":"not_found","message":"Sandbox not found"}}}
            }
            */evt_bad_json {set json {[]}}
            */evt_redirect {
                set status "302 Found"
                set json "{}"
            }
            */evt_closed {return}
            /v1/account {
                if {$method ne "GET" || [dict getdef $headers authorization {}] ne "Bearer sk_test_fixture"} {
                    set status "400 Bad Request"
                    set json {{"error":{"message":"Expected authenticated GET"}}}
                } else {
                    set json {{"object":"account","id":"acct_self"}}
                }
            }
            {/v1/accounts\?limit=1&starting_after=acct_0} {
                set json {{"object":"list","has_more":true,"data":[{"object":"account","id":"acct_1"}]}}
            }
            /v1/events?limit=* {
                set json {{"object":"list","has_more":true,"data":[{"id":"evt_1"}]}}
            }
            */payment_intents/search* {
                set json {{"object":"search_result","has_more":true,"next_page":"page_2","data":[]}}
            }
            default {
                set fields [dict create method [list S $method] target [list S $target] body [list S $body]]
                dict for {name value} $headers {dict set fields $name [list S $value]}
                set json [::tjson::typed_to_json [list M $fields]]
            }
        }
        set bytes [encoding convertto utf-8 $json]
        puts -nonewline $channel "HTTP/1.1 $status\r\nRequest-Id: req_fixture\r\n"
        if {$status eq "302 Found"} {puts -nonewline $channel "Location: /v1/events/evt_wrong\r\n"}
        puts -nonewline $channel "Content-Type: application/json\r\nContent-Length: [string length $bytes]\r\nConnection: close\r\n\r\n"
        puts -nonewline $channel $bytes
    } finally {
        close $channel
    }
}

set server [socket -server serve -myaddr 127.0.0.1 0]
puts [lindex [chan configure $server -sockname] 2]
flush stdout
fileevent stdin readable {if {[gets stdin] < 0 && [eof stdin]} {exit}}
vwait forever
