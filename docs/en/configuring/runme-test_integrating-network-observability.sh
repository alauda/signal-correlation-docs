#!/usr/bin/env bash
# Signal Correlation 集成网络可观测文档测试
# 前置：工作集群上的网络可观测（已部署则复用，否则按网络可观测文档默认配置部署）
# cleanup 只卸载本次测试部署的网络可观测；编排脚本用 --no-cleanup 保留到收尾再 --cleanup-only

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_integrating_network_observability() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 集成网络可观测测试"
    log_info "=========================================="

    check_required_tools envsubst jq || return 1
    : "${SC_WORKLOAD_CLUSTER:?未设置工作集群（SINGLE_CLUSTER_NAME）}"
    local work output rc
    work=$(mktemp -d)

    log_info "步骤 0: 准备工作集群 ${SC_WORKLOAD_CLUSTER} 的网络可观测"
    rc=0
    sc_ensure_netobserv "$SC_WORKLOAD_CLUSTER" || rc=$?
    if [ "$rc" -eq 2 ]; then
        skip_test_env "工作集群 ${SC_WORKLOAD_CLUSTER} 无法部署网络可观测"
        return 0
    fi
    [ "$rc" -eq 0 ] || { log_error "网络可观测部署失败"; return 1; }

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1

    # Credentials 步骤 1（变量块）：密码取自网络可观测的 ck-auth，不打印
    export CLUSTER="$SC_WORKLOAD_CLUSTER"
    export CK_PASSWORD

    log_info "Credentials 步骤 2: 创建 Secret"
    sc_run_block config-netflow:create-credentials-secret || return 1

    log_info "Credentials 步骤 3: 写入集群 ${CLUSTER} 的密码"
    sc_run_block config-netflow:set-credentials-key >/dev/null || return 1

    # Configuring 步骤 1（变量块）：DEFAULT_CK_* 由 sc_ensure_netobserv 导出
    export DEFAULT_CK_USER DEFAULT_CK_NAMESPACE DEFAULT_CK_SERVICE DEFAULT_CK_PORT
    log_info "ClickHouse: ${DEFAULT_CK_SERVICE}.${DEFAULT_CK_NAMESPACE}:${DEFAULT_CK_PORT}，用户 ${DEFAULT_CK_USER}"

    log_info "Configuring 步骤 2: 生成 netflow-patch.yaml"
    sc_print_block config-netflow:netflow-patch-yaml "$work/netflow-patch.yaml" || return 1

    log_info "Configuring 步骤 3: 应用配置"
    sc_run_block config-netflow:apply-netflow-patch "$work" || return 1
    # 步骤 4 为可选的直连方式，测试环境走平台代理，不执行

    log_info "验证 1: 等待实例就绪"
    sc_run_block config-netflow:wait-ready || return 1

    log_info "验证 2: 工作集群 ${CLUSTER} 的 list_domains 包含 netflow"
    output=$(sc_doc_list_domains "$SC_WORKLOAD_CLUSTER") || {
        log_error "list_domains 调用失败: $output"
        return 1
    }
    if ! __cmp_lines "$output" "+ netflow"; then
        log_error "list_domains 不含 netflow，实际: $output"
        return 1
    fi

    log_info "附加验证: netflow 查询（等待流量写入）"
    sc_mcp_start || return 1
    rc=0
    {
        sc_assert_domains "$SC_WORKLOAD_CLUSTER" netflow &&
        sc_wait_query "$SC_WORKLOAD_CLUSTER" 'netflow:network:{DstK8S_Type="Pod"}' 600
    } || rc=$?
    sc_mcp_stop
    [ "$rc" -eq 0 ] || return "$rc"

    rm -rf "$work"
    unset CK_PASSWORD
    log_success "=========================================="
    log_success "Signal Correlation 集成网络可观测测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}

cleanup_integrating_network_observability() {
    : "${SC_WORKLOAD_CLUSTER:?未设置工作集群（SINGLE_CLUSTER_NAME）}"
    sc_teardown_netobserv "$SC_WORKLOAD_CLUSTER"
}
