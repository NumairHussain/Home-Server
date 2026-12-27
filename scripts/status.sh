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

# Navigate to repository root
cd "$(dirname "$0")/.." || exit 1

# Validate an individual stack
validate_stack() (
    local service=$1
    local passed=0
    local failed=0

    printf "\n========================================================================================================================\n"
    printf "  VALIDATING: %s\n" "$service"
    printf "========================================================================================================================\n\n"

    cd "${STACKS[$service]}" || exit 1

    # Retrieve all containers, including stopped containers
    if ! container_ids=$(docker compose ps -a -q); then
        echo "Error: Failed to retrieve containers"
        exit 1
    fi

    if [[ -z "$container_ids" ]]; then
        echo "Error: No containers found"
        exit 1
    fi

    # Print table header
    printf "%-30s %-15s %-15s %-8s\n" \
        "CONTAINER" "STATUS" "HEALTH" "RESULT"

    printf "%-30s %-15s %-15s %-8s\n" \
        "------------------------------" \
        "---------------" \
        "---------------" \
        "--------"

    # Validate each container
    for container_id in $container_ids; do

        if ! container_info=$(docker inspect --format \
            '{{.Name}}|{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' \
            "$container_id"); then

            printf "%-30s %-15s %-15s %-8s\n" \
                "$container_id" "unknown" "unknown" "FAIL"

            ((failed+=1))
            continue
        fi

        IFS='|' read -r name status health <<< "$container_info"

        name="${name#/}"

        # Determine validation result
        if [[ "$status" != "running" ]] ||
           [[ "$health" != "healthy" && "$health" != "none" ]]; then

            result="FAIL"
            ((failed+=1))

        else

            result="PASS"
            ((passed+=1))

        fi

        # Print container information
        printf "%-30s %-15s %-15s %-8s\n" \
            "$name" "$status" "$health" "$result"

    done

    # Print stack summary
    printf "\n------------------------------------------------------------\n"
    printf "Total Containers: %d\n" "$((passed + failed))"
    printf "Passed:           %d\n" "$passed"
    printf "Failed:           %d\n" "$failed"

    if [[ "$failed" -gt 0 ]]; then
        printf "Stack Result:     FAILED\n"
        exit 1
    else
        printf "Stack Result:     PASSED\n"
        exit 0
    fi
)

# Validate all stacks
if [[ "$STACK" == "All Services" ]]; then

    passed_stacks=0
    failed_stacks=0

    while IFS= read -r service; do

        if validate_stack "$service"; then
            ((passed_stacks+=1))
        else
            ((failed_stacks+=1))
        fi

    done < <(printf '%s\n' "${!STACKS[@]}" | sort)

    # Print overall summary
    printf "\n============================================================\n"
    printf "  OVERALL VALIDATION SUMMARY\n"
    printf "============================================================\n\n"

    printf "Total Stacks:  %d\n" "${#STACKS[@]}"
    printf "Passed Stacks: %d\n" "$passed_stacks"
    printf "Failed Stacks: %d\n" "$failed_stacks"

    if [[ "$failed_stacks" -gt 0 ]]; then
        printf "Final Result:  FAILED\n"
        exit 1
    else
        printf "Final Result:  PASSED\n"
        exit 0
    fi

    printf ".\n"
    printf ".\n"
    printf ".\n"
    printf ".\n"
    printf ".\n"
    printf ".\n"
    printf ".\n"

# Validate an individual stack
elif [[ -n "$STACK" && -n "${STACKS[$STACK]}" ]]; then

    validate_stack "$STACK"
    exit $?

else

    echo "Error: Invalid service name"
    exit 1

fi