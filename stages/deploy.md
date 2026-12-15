Invoke the `deploy-pipeline` skill and follow it to the end.
The conductor then checks this gate: Dockerfile, deploy/base, overlays dev/qa/prod with the right namespace, `image: <slug>` untagged and `imagePullPolicy: IfNotPresent`, manifests confined to the product's namespaces with the pod baseline (`manifests.sh --baseline`), smoke.sh, runbook with Rollback; check.sh green
