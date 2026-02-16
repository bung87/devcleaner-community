# Chronicles log configuration - output to file in user's home directory
# This will create ~/.mk2_scan_results.log with structured scan results

# Set log level to INFO to capture scan results (debug is too verbose)
# switch("define", "chronicles_log_level=INFO")

# Use textlines format for human-readable output
switch("define", "chronicles_sinks=textlines[file]")

# Disable thread ID in log output
switch("define", "chronicles_thread_ids=no")
