#!/usr/bin/env bash
# Signal Correlation 排障文档测试（global 集群）：只读命令 + 调整日志级别后恢复

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_troubleshooting() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 排障测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    local output orig

    log_info "步骤 1: 查看状态条件"
    output=$(runme run troubleshooting:get-conditions 2>&1)
    if ! __cmp_lines "$output" "+ Ready=True"; then
        log_error "实例未就绪，实际输出: $output"
        return 1
    fi

    log_info "步骤 2: 查看服务日志"
    runme run troubleshooting:get-logs >/dev/null 2>&1 || {
        log_error "获取服务日志失败"
        return 1
    }

    log_info "步骤 3: 调高日志级别（完成后恢复原值）"
    orig=$(kubectl get signalcorrelation signal-correlation -o jsonpath='{.spec.deployment.logLevel}')
    sc_run_block troubleshooting:set-log-level || return 1
    if [ "$(kubectl get signalcorrelation signal-correlation -o jsonpath='{.spec.deployment.logLevel}')" != "2" ]; then
        log_error "logLevel 未改为 2"
        return 1
    fi
    kubectl patch signalcorrelation signal-correlation --type merge \
        -p "{\"spec\":{\"deployment\":{\"logLevel\":${orig:-0}}}}" >/dev/null || return 1
    kubectl wait signalcorrelation/signal-correlation --for=condition=Ready --timeout=5m >/dev/null || return 1

    log_info "步骤 4: 查看 Operator 日志"
    runme run troubleshooting:get-operator-logs >/dev/null 2>&1 || {
        log_error "获取 Operator 日志失败"
        return 1
    }

    log_success "=========================================="
    log_success "Signal Correlation 排障测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
