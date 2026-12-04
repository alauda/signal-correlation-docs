#!/usr/bin/env bash
# Signal Correlation 前置条件文档测试：确认 global 上的 cpaas-ca ClusterIssuer 就绪

set -e

# FRAMEWORK_ROOT 由 docs-runme-tests/run.sh 引擎注入
: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_prerequisites() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 前置条件测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1

    log_info "步骤 1: 确认 cpaas-ca ClusterIssuer 就绪"
    local output
    output=$(runme run prerequisites:check-cpaas-ca 2>&1) || {
        log_error "查询 cpaas-ca 失败: $output"
        return 1
    }
    # 期望输出中 AGE 是动态值，只校验名称与 READY 列
    runme print prerequisites:check-cpaas-ca-output >/dev/null || return 1
    if ! __cmp_lines "$output" "$(cat <<'EXP'
+ cpaas-ca
+ True
EXP
)"; then
        log_error "cpaas-ca 未就绪，实际输出: $output"
        return 1
    fi
    log_success "cpaas-ca 已就绪"

    log_success "=========================================="
    log_success "Signal Correlation 前置条件测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
