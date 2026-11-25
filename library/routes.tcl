# Each entry gives the HTTP method and path relative to the resource collection.
namespace eval ::stripe {
    variable routes {
        account {
            retrieve {get {}}
        }
        accounts {
            retrieve {get :connected_account}
            list     {get {}}
        }
        customer_sessions {
            create {post {}}
        }
        customers {
            create                  {post {}}
            list                    {get {}}
            search                  {get search}
            retrieve                {get :customer}
            update                  {post :customer}
            delete                  {delete :customer}
            list_payment_methods    {get :customer/payment_methods}
            retrieve_payment_method {get :customer/payment_methods/:payment_method}
        }
        events {
            list     {get {}}
            retrieve {get :id}
        }
        payment_intents {
            create                  {post {}}
            list                    {get {}}
            search                  {get search}
            retrieve                {get :intent}
            update                  {post :intent}
            confirm                 {post :intent/confirm}
            capture                 {post :intent/capture}
            cancel                  {post :intent/cancel}
            increment_authorization {post :intent/increment_authorization}
            apply_customer_balance  {post :intent/apply_customer_balance}
            verify_microdeposits    {post :intent/verify_microdeposits}
            list_amount_details_line_items {get :intent/amount_details_line_items}
        }
        setup_intents {
            create               {post {}}
            list                 {get {}}
            retrieve             {get :intent}
            update               {post :intent}
            confirm              {post :intent/confirm}
            cancel               {post :intent/cancel}
            verify_microdeposits {post :intent/verify_microdeposits}
        }
        setup_attempts {
            list {get {}}
        }
        payment_methods {
            create   {post {}}
            list     {get {}}
            retrieve {get :payment_method}
            update   {post :payment_method}
            attach   {post :payment_method/attach}
            detach   {post :payment_method/detach}
        }
        charges {
            create          {post {}}
            list            {get {}}
            search          {get search}
            retrieve        {get :charge}
            update          {post :charge}
            capture         {post :charge/capture}
            refund          {post :charge/refund}
            list_refunds    {get :charge/refunds}
            create_refund   {post :charge/refunds}
            retrieve_refund {get :charge/refunds/:refund}
            update_refund   {post :charge/refunds/:refund}
        }
        refunds {
            create   {post {}}
            list     {get {}}
            retrieve {get :refund}
            update   {post :refund}
            cancel   {post :refund/cancel}
        }
        webhook_endpoints {
            create   {post {}}
            list     {get {}}
            retrieve {get :webhook_endpoint}
            update   {post :webhook_endpoint}
            delete   {delete :webhook_endpoint}
        }
        claimable_sandboxes {
            create                {post {}}
            retrieve              {get :id}
            renew_onboarding_link {post :id/renew_onboarding_link}
        }
    }
}
