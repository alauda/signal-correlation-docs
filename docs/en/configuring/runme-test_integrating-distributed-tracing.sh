#!/usr/bin/env bash
# Signal Correlation 集成分布式追踪文档测试（配置在 global，查询工作集群的多租户追踪）

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_integrating_distributed_tracing() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 集成分布式追踪测试"
    log_info "=========================================="

    check_required_tools envsubst jq || return 1
    : "${SC_WORKLOAD_CLUSTER:?未设置工作集群（SINGLE_CLUSTER_NAME）}"
    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    local work output
    work=$(mktemp -d)

    log_info "步骤 1: 获取平台访问地址"
    eval "$(runme print config-trace:get-platform-url)"
    if [ -z "${PLATFORM_URL:-}" ]; then
        log_error "未获取到平台访问地址"
        return 1
    fi
    log_info "平台访问地址: ${PLATFORM_URL}"

    log_info "步骤 2: 生成 trace-patch.yaml"
    sc_print_block config-trace:trace-patch-yaml "$work/trace-patch.yaml" || return 1

    log_info "步骤 3: 应用配置"
    sc_run_block config-trace:apply-trace-patch "$work" || return 1

    log_info "验证 1: 等待实例就绪"
    sc_run_block config-trace:wait-ready || return 1

    log_info "验证 2: 工作集群 ${SC_WORKLOAD_CLUSTER} 的 list_domains 包含 trace"
    output=$(sc_doc_list_domains "$SC_WORKLOAD_CLUSTER") || {
        log_error "list_domains 调用失败: $output"
        return 1
    }
    if ! __cmp_lines "$output" "+ trace"; then
        log_error "list_domains 不含 trace，实际: $output"
        return 1
    fi

    log_info "附加验证: trace 查询"
    sc_mcp_start || return 1
    local rc=0
    {
        sc_assert_domains "$SC_WORKLOAD_CLUSTER" trace &&
        sc_assert_query "$SC_WORKLOAD_CLUSTER" 'trace:span:{resource.k8s.namespace.name="jaeger-system"}' ok
    } || rc=$?
    sc_mcp_stop
    [ "$rc" -eq 0 ] || return "$rc"

    rm -rf "$work"
    log_success "=========================================="
    log_success "Signal Correlation 集成分布式追踪测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
