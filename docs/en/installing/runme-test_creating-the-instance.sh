#!/usr/bin/env bash
# Signal Correlation 实例创建文档测试（global 集群）

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

test_creating_the_instance() {
    log_info "=========================================="
    log_info "开始 Signal Correlation 实例创建测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    local work output expected
    work=$(mktemp -d)

    # 已有实例时不覆盖（文档 YAML 不含追踪 / 网络可观测配置，apply 会把它们删掉）
    if kubectl get signalcorrelation signal-correlation >/dev/null 2>&1; then
        log_warn "实例已存在，跳过步骤 1-3，只做验证"
    else
        log_info "步骤 1: 创建命名空间"
        sc_run_block create-instance:create-namespace || return 1

        log_info "步骤 2: 生成 signal-correlation.yaml"
        sc_print_block create-instance:signal-correlation-yaml "$work/signal-correlation.yaml" || return 1
        if sc_global_needs_tolerations; then
            log_info "global 所有节点都带 control-plane 污点，按文档 note 合并容忍度"
            sc_append_spec_overlay "$work/signal-correlation.yaml" \
                "$(runme print create-instance:tolerations-yaml)" || return 1
        else
            runme print create-instance:tolerations-yaml >/dev/null
            log_info "global 存在无污点节点，不添加容忍度"
        fi

        log_info "步骤 3: 创建实例"
        sc_run_block create-instance:apply-signal-correlation "$work" || return 1
    fi

    log_info "验证 1: 等待实例就绪"
    sc_run_block create-instance:wait-ready || {
        log_error "实例未就绪: $(kubectl get signalcorrelation signal-correlation -o jsonpath='{.status.conditions}' 2>&1)"
        return 1
    }

    log_info "验证 2: 查看实例"
    output=$(runme run create-instance:get-instance 2>&1)
    expected=$(runme print create-instance:get-instance-output)
    # VERSION 与 AGE 是动态值，只校验表头、名称与 READY
    if ! __cmp_lines "$output" "$(printf '%s\n' "$expected" | awk 'NR<=2 {print "+ " $1; print "+ " $2}')"; then
        log_error "实例状态不符，期待形如: $expected"
        log_error "实际输出: $output"
        return 1
    fi

    log_info "验证 3: 查看状态条件"
    output=$(runme run create-instance:get-conditions 2>&1)
    expected=$(runme print create-instance:get-conditions-output)
    # 每个条件都要出现，顺序不限
    if ! __cmp_lines "$output" "$(printf '%s\n' "$expected" | sed 's/^/+ /')"; then
        log_error "状态条件不符，期待: $expected"
        log_error "实际输出: $output"
        return 1
    fi

    rm -rf "$work"
    log_success "=========================================="
    log_success "Signal Correlation 实例创建测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
