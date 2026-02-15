# Chronicles log configuration - output to file in user's home directory
# This will create ~/.mk2_scan_results.log with structured scan results

# Set log level to INFO to capture scan results (debug is too verbose)
switch("define", "chronicles_log_level=INFO")

# Use textlines format for human-readable output
switch("define", "chronicles_sinks=textlines[file]")

# Disable thread ID in log output
switch("define", "chronicles_thread_ids=no")

# To enable file logging, you can:
# 1. Set environment variable before running:
#    export CHRONICLES_LOG_FILE="$HOME/.mk2_scan_results.log"
#    ./mac_dev_cleaner
#
# 2. Or redirect stderr to file:
#    ./mac_dev_cleaner 2> "$HOME/.mk2_scan_results.log"
#
# 3. Or use chronicles file sink (requires chronicles configuration):
# switch("define", "chronicles_default_output=file:$HOME/.mk2_scan_results.log")
