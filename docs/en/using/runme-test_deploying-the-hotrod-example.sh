#!/usr/bin/env bash
# HotROD 示例部署文档测试：项目在 global，HotROD 与告警在工作集群；附加跨 domain 关联验证

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

# 文档变量块的取值（镜像在启用 mesh-v2-test-suite 插件时取自其镜像清单）
_sc_hotrod_env() {
    : "${SC_WORKLOAD_CLUSTER:?未设置工作集群（SINGLE_CLUSTER_NAME）}"
    export CLUSTER="$SC_WORKLOAD_CLUSTER"
    export PROJECT="${SC_HOTROD_PROJECT:-hotrod}"
    HOTROD_IMAGE=$(sc_image jaegertracing/example-hotrod:2.23.0) || return 1
    CURL_IMAGE=$(sc_image curlimages/curl:8.16.0) || return 1
    export HOTROD_IMAGE CURL_IMAGE
    export OTLP_ENDPOINT="http://otel-collector.jaeger-system.svc.cluster.local:4318"
}

test_deploying_the_hotrod_example() {
    log_info "=========================================="
    log_info "开始 HotROD 示例部署测试"
    log_info "=========================================="

    check_required_tools envsubst jq || return 1
    _sc_hotrod_env || return 1
    local work output
    work=$(mktemp -d)

    log_info "Creating the project 步骤 2: 在 global 创建项目 ${PROJECT}"
    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    sc_run_block hotrod:create-project || return 1

    select_test_context "$SC_WORKLOAD_CLUSTER" || return 1
    log_info "Deploying 步骤 2: 创建命名空间"
    sc_run_block hotrod:create-namespace-front || return 1
    sc_run_block hotrod:create-namespace-back || return 1

    log_info "Deploying 步骤 3-4: 生成 YAML（镜像 ${HOTROD_IMAGE}、${CURL_IMAGE}）"
    sc_print_block hotrod:hotrod-front-yaml "$work/hotrod-front.yaml" || return 1
    sc_print_block hotrod:hotrod-back-yaml "$work/hotrod-back.yaml" || return 1

    log_info "Deploying 步骤 5: 部署 HotROD"
    sc_run_block hotrod:apply-hotrod-front "$work" || return 1
    sc_run_block hotrod:apply-hotrod-back "$work" || return 1

    log_info "验证 1: 等待工作负载就绪"
    sc_run_block hotrod:wait-workloads || return 1

    log_info "验证 2: loadgen 得到响应"
    runme print hotrod:check-loadgen-logs-output >/dev/null
    # 失败是随机的，示例输出不能逐行比对；只要求最近的请求里有成功的
    local _
    for _ in $(seq 1 12); do
        output=$(runme run hotrod:check-loadgen-logs 2>&1)
        __cmp_contains "$output" "ok customer=" && break
        sleep 5
    done
    if ! __cmp_contains "$output" "ok customer="; then
        log_error "loadgen 没有成功的请求，实际输出: $output"
        return 1
    fi

    log_info "Creating an alert 步骤 1: 生成 hotrod-alert.yaml"
    sc_print_block hotrod:hotrod-alert-yaml "$work/hotrod-alert.yaml" || return 1
    log_info "Creating an alert 步骤 2: 创建告警规则"
    sc_run_block hotrod:apply-hotrod-alert "$work" || return 1

    log_info "附加验证: 告警、调用链、网络流与跨 domain 关联"
    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    sc_mcp_start || return 1
    local rc=0 alert_query='alert:alert:{"alert_resource":"hotrod-frontend-cpu"}'
    {
        sc_wait_query "$CLUSTER" "$alert_query" 420 &&
        sc_wait_query "$CLUSTER" 'trace:span:{resource.k8s.namespace.name="hotrod-front"}' 300 &&
        _sc_hotrod_trace_id &&
        _sc_hotrod_netflow &&
        sc_assert_goals "$CLUSTER" "$alert_query" k8s:Pod.v1 log:application trace:span
    } || rc=$?
    sc_mcp_stop
    [ "$rc" -eq 0 ] || return "$rc"

    rm -rf "$work"
    log_success "=========================================="
    log_success "HotROD 示例部署测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}

# HotROD 产生数据后，在同一 MCP 会话中执行追踪集成文档的查询块。
_sc_hotrod_trace_id() {
    local find_spans check_trace_id check_operation_name
    log_info "验证追踪集成文档: 按命名空间、trace ID 和操作名查询 span"
    find_spans=$(runme print config-trace:find-spans) || return 1
    check_trace_id=$(runme print config-trace:check-trace-id) || return 1
    check_operation_name=$(runme print config-trace:check-operation-name) || return 1
    printf '%s\n' "$find_spans" "$check_trace_id" "$check_operation_name" |
        MCP_URL="$SC_MCP_URL" MCP_SESSION="$SC_MCP_SESSION" TOKEN="$ACP_API_TOKEN" bash -eo pipefail
}

# 只有工作集群确实没部署网络可观测时才跳过网络流验证；MCP 调用失败、
# 或已部署网络可观测却没有 netflow domain，都判失败
_sc_hotrod_netflow() {
    local state out
    state=$(sc_domain_state "$CLUSTER" netflow) || return 1
    if [ "$state" = absent ]; then
        if out=$(kubectl --context "$CLUSTER" get flowcollector cluster 2>&1); then
            log_error "[附加验证] ${CLUSTER} 已部署网络可观测，但 Signal Correlation 没有 netflow domain"
            return 1
        fi
        case "$out" in
            *NotFound*|*"the server doesn't have a resource type"*) ;;
            *) log_error "[附加验证] 查询 ${CLUSTER} 的 FlowCollector 失败: ${out}"; return 1 ;;
        esac
        log_warn "[附加验证] ${CLUSTER} 未部署网络可观测，跳过网络流验证"
        return 0
    fi
    sc_wait_query "$CLUSTER" 'netflow:network:{SrcK8S_Namespace="hotrod-front"}' 300
}

cleanup_deploying_the_hotrod_example() {
    log_info "=========================================="
    log_info "清理 HotROD 示例"
    log_info "=========================================="
    _sc_hotrod_env || return 1
    local rc=0

    select_test_context "$SC_WORKLOAD_CLUSTER" || return 1
    sc_run_block hotrod:delete-hotrod-alert || rc=1
    sc_run_block hotrod:delete-namespaces || rc=1

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    sc_run_block hotrod:delete-project || rc=1

    [ "$rc" -eq 0 ] && log_success "HotROD 示例清理完成"
    return "$rc"
}
