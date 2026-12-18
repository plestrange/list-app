#!/usr/bin/env bash
# Give the GitHub Actions deploys their settings, as repository variables (not secrets: none
# of them is a credential). Run after a Terraform apply that changes the outputs, or after
# rebuilding app/prod.json. Needs gh (signed in) and terraform (initialised here).
set -euo pipefail
cd "$(dirname "$0")"

out() { terraform output -raw "$1"; }
prod_config=../app/prod.json
# Always rebuilt, so a rerun after an output changes never uploads the old settings.
../app/tool/make_prod_config.sh

gh variable set WIF_PROVIDER --body "$(out workload_identity_provider)"
gh variable set DEPLOYER --body "$(out deployer_service_account)"
gh variable set GCP_PROJECT --body "$(out project_id)"
gh variable set PROD_CONFIG < "$prod_config"
