// =====================================================================
// Power Query (M) - load the star schema exported by python/export_powerbi.py
// 1. Home > Transform data > New Parameter: DataFolder (Text) =
//    full path to this repo's powerbi\data\ folder, ending with a backslash
// 2. New Source > Blank Query > Advanced Editor, paste one query per table
// =====================================================================

// ---- fact_transactions ----
let
    Source   = Csv.Document(File.Contents(DataFolder & "fact_transactions.csv"),
                            [Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv]),
    Headers  = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed    = Table.TransformColumnTypes(Headers, {
                   {"transaction_id", type text}, {"transaction_ts", type datetime},
                   {"txn_date", type date}, {"txn_hour", Int64.Type},
                   {"customer_id", type text}, {"merchant_id", type text},
                   {"amount", Currency.Type}, {"payment_method", type text},
                   {"issuing_bank", type text}, {"device_type", type text},
                   {"status", type text}, {"is_success", Int64.Type},
                   {"failure_reason", type text}, {"is_fraud", Int64.Type},
                   {"processing_time_ms", Int64.Type}, {"mdr_fee", Currency.Type}}),
    // bucket columns used by slicers and the fraud page
    AmountBand = Table.AddColumn(Typed, "amount_band", each
                   if [amount] >= 15000 then "15k+" else if [amount] >= 5000 then "5k-15k"
                   else if [amount] >= 1000 then "1k-5k" else "<1k", type text),
    TimeBand   = Table.AddColumn(AmountBand, "time_band", each
                   if [txn_hour] < 5 then "Late night (0-5)" else if [txn_hour] < 12 then "Morning"
                   else if [txn_hour] < 17 then "Afternoon" else "Evening", type text)
in
    TimeBand

// ---- dim_date ----
let
    Source  = Csv.Document(File.Contents(DataFolder & "dim_date.csv"), [Delimiter = ",", Encoding = 65001]),
    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed   = Table.TransformColumnTypes(Headers, {
                  {"date_key", type date}, {"year", Int64.Type}, {"quarter", type text},
                  {"month_num", Int64.Type}, {"month_name", type text}, {"year_month", type text},
                  {"day_of_month", Int64.Type}, {"day_of_week", Int64.Type}, {"day_name", type text},
                  {"is_weekend", Int64.Type}, {"is_salary_window", Int64.Type},
                  {"is_festive_season", Int64.Type}})
in
    Typed

// ---- dim_customer ----
let
    Source  = Csv.Document(File.Contents(DataFolder & "dim_customer.csv"), [Delimiter = ",", Encoding = 65001]),
    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed   = Table.TransformColumnTypes(Headers, {{"signup_date", type date}})
in
    Typed

// ---- dim_merchant ----
let
    Source  = Csv.Document(File.Contents(DataFolder & "dim_merchant.csv"), [Delimiter = ",", Encoding = 65001]),
    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed   = Table.TransformColumnTypes(Headers, {{"onboarded_date", type date}, {"mdr_rate", type number}})
in
    Typed

// ---- rfm_customer_segments ----
let
    Source  = Csv.Document(File.Contents(DataFolder & "rfm_customer_segments.csv"), [Delimiter = ",", Encoding = 65001]),
    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed   = Table.TransformColumnTypes(Headers, {
                  {"recency_days", Int64.Type}, {"frequency", Int64.Type}, {"monetary", Currency.Type},
                  {"r_score", Int64.Type}, {"f_score", Int64.Type}, {"m_score", Int64.Type}})
in
    Typed
