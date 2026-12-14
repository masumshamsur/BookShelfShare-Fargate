# Phase 6: Monitoring

## 🎯 Goal
You find out about problems before your users do: alarms on all three tiers send you an email, and one dashboard shows the health of the whole stack, including how many tasks are running.

## 📂 Read first
- [`terraform/modules/monitoring/main.tf`](../terraform/modules/monitoring/main.tf): 6 alarms (ECS CPU, ECS memory, ALB 5xx, unhealthy targets, RDS CPU, RDS storage), 1 SNS topic, 1 dashboard

## 🛠 Build

1. Set `alert_email = "you@example.com"` in `terraform.tfvars`.
2. Uncomment `module "monitoring"` in `main.tf` and the PHASE 6 output.
3. Run:

```bash
terraform init && terraform apply
```

4. **Check your inbox** for *AWS Notification - Subscription Confirmation* and click **Confirm subscription**. No confirmation means no alerts.

## ✅ Verify

**Dashboard:**

```bash
open "$(terraform output -raw dashboard_url)"
```

Use the website for a minute so the graphs have data, then screenshot the dashboard for your README.

**Fire a test alarm:**

```bash
aws cloudwatch set-alarm-state --alarm-name bookshelf-ecs-api-5xx --state-value ALARM --state-reason "Testing the alert pipeline"
```

You should get an email within a minute. The alarm returns to OK at its next evaluation, which sends a second email.

**Search the app logs:** CloudWatch → *Logs Insights* → log group `/ecs/bookshelf-ecs/api` → run:

```
fields @timestamp, method, path, status, ms
| filter ispresent(status)
| sort @timestamp desc
| limit 50
```

## 🔑 IAM moment
The alarms publish to SNS without any role you created, because CloudWatch alarms in the same account can publish to your SNS topics through its default topic policy (a resource-based policy).

The **logs** got here through the **task execution role** (`WriteContainerLogs`: `logs:CreateLogStream` + `logs:PutLogEvents` on this one log group). Your app just prints to stdout; ECS ships it. Remove that statement and new tasks fail to start, because ECS can't create their log stream.

**Container Insights** (enabled on the cluster) adds per-task metrics in the `ECS/ContainerInsights` namespace, such as `RunningTaskCount`. The dashboard's "running tasks" graph uses it.

## 🧠 Check yourself
1. Why does the 5xx alarm use `treat_missing_data = "notBreaching"`?
2. `UnHealthyHostCount > 0` fires even though ECS replaces bad tasks automatically. Why would you still want to know?
3. What would you add for production? (Ideas: p95 latency alarm, running tasks below desired, RDS connection count, WAF blocked requests, an EventBridge rule for "deployment failed".)

## 💰 Cost
Alarms and the dashboard are in the free tier (10 alarms, 3 dashboards). Container Insights costs a little (custom metrics and a log group): cents per day at this size. Set `enable_container_insights = false` to skip it.
