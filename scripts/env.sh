export CLOUD=us-east-2 ONPREM=us-west-2 AWS_PAGER=""
cd "$(dirname "${BASH_SOURCE[0]}")/.."
out() { aws cloudformation describe-stacks --region "$1" --stack-name "$2" --query "Stacks[0].Outputs[?OutputKey=='$3'].OutputValue" --output text; }
stack() { # region name template [params]
  local r=$1 n=$2 t=$3; shift 3
  aws cloudformation deploy --region "$r" --stack-name "$n" --template-file "templates/$t" \
    --capabilities CAPABILITY_IAM --no-fail-on-empty-changeset ${@:+--parameter-overrides "$@"}
}
onprem() { # run a shell command on the on-prem router through SSM
  local id cmd; id=$(out $ONPREM hybrid-onprem RouterId)
  cmd=$(aws ssm send-command --region $ONPREM --instance-ids "$id" --document-name AWS-RunShellScript \
    --parameters "$(jq -n --arg c "$1" '{commands:[$c]}')" --query Command.CommandId --output text)
  sleep 3
  while aws ssm get-command-invocation --region $ONPREM --command-id "$cmd" --instance-id "$id" \
    --query Status --output text | grep -qE 'Pending|InProgress|Delayed'; do sleep 5; done
  aws ssm get-command-invocation --region $ONPREM --command-id "$cmd" --instance-id "$id" \
    --query '[StandardOutputContent,StandardErrorContent]' --output text
}
