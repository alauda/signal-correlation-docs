#!/usr/bin/env bash
# Signal Correlation 卸载文档测试（global 集群，CLI 方式）
# Hyperflux 未纳入自动化测试，「Unregistering from Alauda Hyperflux」不执行

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_uninstalling_signal_correlation() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 卸载测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1

    log_info "步骤 1: 删除实例"
    sc_run_block uninstall:delete-instance || return 1
    log_info "步骤 2: 等待 Deployment 删除"
    sc_run_block uninstall:wait-deployment-deleted || return 1
    log_info "步骤 3: 删除订阅"
    sc_run_block uninstall:delete-subscription || return 1
    log_info "步骤 4: 删除命名空间"
    sc_run_block uninstall:delete-namespace-system || return 1
    sc_run_block uninstall:delete-namespace-operator || return 1
    log_info "步骤 5: 删除 CRD"
    sc_run_block uninstall:delete-crd || return 1

    # 确认文档描述的结果：CRD 与两个命名空间都已删除
    log_info "验证: 资源已删除"
    if kubectl get crd signalcorrelations.signalcorrelation.alauda.io >/dev/null 2>&1; then
        log_error "CRD 仍存在"
        return 1
    fi
    local ns
    for ns in signal-correlation-system signal-correlation-operator; do
        kubectl wait --for=delete "namespace/${ns}" --timeout=5m >/dev/null 2>&1 || {
            log_error "命名空间 ${ns} 未删除"
            return 1
        }
    done

    log_success "=========================================="
    log_success "Signal Correlation 卸载测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
