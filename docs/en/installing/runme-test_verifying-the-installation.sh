#!/usr/bin/env bash
# Signal Correlation 安装验证文档测试：按文档用 curl 调用 MCP，并附加各 domain 的查询验证

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_verifying_the_installation() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 安装验证测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    sc_ensure_timeout

    log_info "步骤 1: 设置平台管理员 Token（自动获取，不打印）"
    ensure_acp_api_token >/dev/null || return 1
    export TOKEN="$ACP_API_TOKEN"

    # 后续代码块依赖前面导出的变量（PF_PID、MCP_URL、MCP_SESSION），在当前 shell 中执行
    log_info "步骤 2: 端口转发到 Signal Correlation 服务"
    eval "$(runme print verify-install:port-forward)" || {
        log_error "端口转发失败"
        return 1
    }

    local rc=0
    _sc_verify_mcp || rc=$?

    log_info "步骤 6: 停止端口转发"
    eval "$(runme print verify-install:stop-port-forward)" || true
    unset TOKEN
    [ "$rc" -eq 0 ] || return "$rc"

    log_info "附加验证: 各 domain 查询"
    sc_mcp_start || return 1
    rc=0
    {
        sc_assert_domains "$SC_GLOBAL_CLUSTER" alert k8s log metric &&
        sc_assert_query "$SC_GLOBAL_CLUSTER" 'k8s:Namespace:{"name":"signal-correlation-system"}' nonempty &&
        sc_assert_query "$SC_GLOBAL_CLUSTER" 'metric:metric:up' nonempty &&
        sc_assert_query "$SC_GLOBAL_CLUSTER" 'log:application:{"namespace":"signal-correlation-system"}' ok &&
        sc_assert_query "$SC_GLOBAL_CLUSTER" 'alert:alert:{"namespace":"cpaas-system"}' ok
    } || rc=$?
    sc_mcp_stop
    [ "$rc" -eq 0 ] || return "$rc"

    log_success "=========================================="
    log_success "Signal Correlation 安装验证测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}

_sc_verify_mcp() {
    local output expected

    log_info "步骤 3: 建立 MCP 会话"
    eval "$(runme print verify-install:initialize)"
    if [ -z "${MCP_SESSION:-}" ]; then
        log_error "未获取到 Mcp-Session-Id"
        return 1
    fi

    log_info "步骤 4: 完成会话初始化"
    output=$(eval "$(runme print verify-install:initialized)" 2>&1)
    expected=$(runme print verify-install:initialized-output)
    if ! __cmp_same "$output" "$expected"; then
        log_error "notifications/initialized 返回不符，期待: $expected 实际: $output"
        return 1
    fi

    log_info "步骤 5: 调用 list_domains（global 集群）"
    export CLUSTER="$SC_GLOBAL_CLUSTER"
    output=$(eval "$(runme print verify-install:list-domains)" 2>&1)
    expected=$(runme print verify-install:list-domains-output)
    if ! __cmp_lines "$output" "$(printf '%s\n' "$expected" | sed 's/^/+ /')"; then
        log_error "list_domains 不符，期待: $expected"
        log_error "实际输出: $output"
        return 1
    fi
    log_success "list_domains 通过"
}
