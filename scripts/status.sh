#!/bin/bash

# Gathering Input
STACK=$1

# Define stack locations
declare -A STACKS
STACKS[Actual-Budget]="./actual-budget"
STACKS[Blamp]="./blamp"
STACKS[Jellyfin]="./jellyfin"
STACKS[Johnson]="./johnson"
STACKS[Nginx]="./nginx"
STACKS[Olympus]="./olympus"
STACKS[Pi-Hole]="./pi-hole"

# Navigate to the repository root
cd "$(dirname "$0")/.." || exit 1

# Validate an individual stack
validate_stack() (
    local service=$1
    local failed=0

    echo "Validating $service..."

    cd "${STACKS[$service]}" || exit 1

    # Retrieve all containers, including stopped containers
    container_ids=$(docker compose ps -a -q) || exit 1

    if [[ -z "$container_ids" ]]; then
        echo "Error: No containers found for $service"
        exit 1
    fi

    for container_id in $container_ids; do

        # Retrieve container name, status, and health
        container_info=$(docker inspect --format \
            '{{.Name}}|{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' \
            "$container_id") || exit 1

        IFS='|' read -r name status health <<< "$container_info"

        name="${name#/}"

        # Validate container status and health
        if [[ "$status" != "running" ]] ||
           [[ "$health" != "healthy" && "$health" != "none" ]]; then

            echo "[FAIL] $name | Status: $status | Health: $health"
            failed=1
        else
            echo "[PASS] $name | Status: $status | Health: $health"
        fi

    done

    exit "$failed"
)

# Validate the selected stack or all stacks
if [[ "$STACK" == "All Services" ]]; then

    failed=0

    for service in "${!STACKS[@]}"; do
        validate_stack "$service" || failed=1
        echo ""
    done

    exit "$failed"

elif [[ -n "$STACK" && -n "${STACKS[$STACK]}" ]]; then

    validate_stack "$STACK"
    exit $?

else
    echo "Error: Invalid service name"
    exit 1
fi