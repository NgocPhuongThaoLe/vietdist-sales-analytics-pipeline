# Documentation

What each document answers, in reading order. The project overview is in the [main README](../README.md).

| Folder | File | What it answers |
|---|---|---|
| – | [`setup.md`](setup.md) | How do I install and run the project locally? |
| design | [`data_sources.md`](design/data_sources.md) | What is in the 10 source files: content, volume, scope rules, column types? |
| design | [`power_bi_design_thinking.md`](design/power_bi_design_thinking.md) | Who uses the dashboard, and what do they need from it? |
| layers | [`bronze_layer.md`](layers/bronze_layer.md) | How are the files loaded into `raw`: parsing, metadata, hash skip, ingestion log? |
| layers | [`silver_layer.md`](layers/silver_layer.md) | How are the raw tables cleaned, typed and tested in `staging`? |
| layers | [`gold_layer.md`](layers/gold_layer.md) | What is in the star schema and marts: grain, row counts, decisions, reconciliation? |
| layers | [`power_bi_layer.md`](layers/power_bi_layer.md) | Which visual answers which business question, and how is each number checked? |
| quality | [`data_issues.md`](quality/data_issues.md) | Which data quality issues exist (DQ01–DQ24), how big are they, how are they handled and tested? |
| quality | [`assumptions_log.md`](quality/assumptions_log.md) | Which business rules were chosen where the data allows more than one reading, and why? |
| quality | [`testing_validation.md`](quality/testing_validation.md) | Which tests and reconciliation checks run, with expected vs actual? |
| notes | [`pain_points.md`](notes/pain_points.md) | What did plain SQL cost compared with dbt, and why does Airflow come next? |
| notes/archive | [`gold_plan.md`](notes/archive/gold_plan.md) | How was the Gold phase planned (superseded, kept for history)? |
| – | [`changelog.md`](changelog.md) | What changed in each version? |
