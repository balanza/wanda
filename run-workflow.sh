#! /bin/bash
set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

workflow_id=${1:-required}
args=${2:-""}

result=$(curl -s -X POST http://localhost:4001/api/v1/workflows -H 'Content-Type: application/json' -d '{"script_id": "'"${workflow_id}"'", "arguments": ["'"${args}"'"]}' )

id=$(echo "$result" | jq -r '.id')
status=$(echo "$result" | jq -r '.status')
result="{}"
num_invocations=$(echo "$result" | jq -r '.action_invocations | length')

echo -e "\n${CYAN}${BOLD}Started workflow${NC} ${BOLD}$id${NC} with initial status ${YELLOW}$status${NC}\n"

while [ "$status" == "running" ]; do
  echo -e "${YELLOW}Workflow $id is still running... (${num_invocations} actions done)${NC}"
  sleep 1
  result=$(curl -s -X GET http://localhost:4001/api/v1/workflows/"$id")
  status=$(echo "$result" | jq -r '.status')
  num_invocations=$(echo "$result" | jq -r '.action_invocations | length')
done

if [ "$status" == "failed" ]; then
  echo -e "\n${RED}${BOLD}Workflow $id failed${NC}\n"
  echo "$result" | jq
elif [ "$status" == "completed" ]; then
  echo -e "\n${GREEN}${BOLD}Workflow $id completed (${num_invocations} actions done)${NC}\n"
  echo "$result" | jq -r '.result'
else
  echo -e "\n${YELLOW}${BOLD}Workflow $id finished with status: $status${NC}\n"
  echo "$result" | jq
fi
