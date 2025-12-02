#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Health Check Script
# =============================================================================

set -e

SERVICE_NAME="${SERVICE_NAME:-ibmi-mcp-server}"
SERVICE_PORT="${SERVICE_PORT:-3010}"
SERVICE_HOST="${SERVICE_HOST:-localhost}"
MAX_RETRIES="${MAX_RETRIES:-5}"
RETRY_DELAY="${RETRY_DELAY:-10}"
PASE_BIN="/QOpenSys/pkgs/bin"

echo "🔍 Checking IBM i MCP Server health..."

# Check if service is running via Service Commander
if ! "${PASE_BIN}/sc" status "$SERVICE_NAME" | grep -q "running"; then
    echo "❌ Service $SERVICE_NAME is not running"
    exit 1
fi

echo "✅ Service is running"

# Check HTTP endpoint
for i in $(seq 1 $MAX_RETRIES); do
    if "${PASE_BIN}/curl" -sf "http://${SERVICE_HOST}:${SERVICE_PORT}/health" > /dev/null; then
        echo "✅ Health endpoint is responding"
        
        # Get health status
        HEALTH_STATUS=$("${PASE_BIN}/curl" -s "http://${SERVICE_HOST}:${SERVICE_PORT}/health" | \
            "${PASE_BIN}/python3" -c "import sys, json; print(json.load(sys.stdin).get('status', 'unknown'))")
        
        if [ "$HEALTH_STATUS" = "healthy" ]; then
            echo "✅ Service is healthy"
            exit 0
        else
            echo "⚠️  Service status: $HEALTH_STATUS"
        fi
    fi
    
    if [ $i -lt $MAX_RETRIES ]; then
        echo "⏳ Retry $i/$MAX_RETRIES - waiting ${RETRY_DELAY}s..."
        sleep $RETRY_DELAY
    fi
done

echo "❌ Health check failed after $MAX_RETRIES attempts"
exit 1

# Made with Bob
