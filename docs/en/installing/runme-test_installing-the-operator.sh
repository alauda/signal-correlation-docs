#!/usr/bin/env bash
# Signal Correlation Operator 安装文档测试（global 集群，CLI 安装）

set -e

: "${FRAMEWORK_ROOT:?该脚本需经 docs-runme-tests/run.sh 运行}"

source "$FRAMEWORK_ROOT/framework/common.sh"
source "$FRAMEWORK_ROOT/framework/verify.sh"
source "$FRAMEWORK_ROOT/projects/signalcorrelation/project.sh"

_sc_operator_installed() {
    local csv
    csv=$(kubectl -n signal-correlation-operator get subscription signal-correlation-operator \
        -o jsonpath='{.status.installedCSV}' 2>/dev/null) || return 1
    [ -n "$csv" ] && [ "$(kubectl -n signal-correlation-operator get csv "$csv" \
        -o jsonpath='{.status.phase}' 2>/dev/null)" = "Succeeded" ]
}

test_installing_the_operator() {
    log_info "=========================================="
    log_info "开始 Signal Correlation Operator 安装测试"
    log_info "=========================================="

    select_test_context "$SC_GLOBAL_CLUSTER" || return 1
    local work output expected csv
    work=$(mktemp -d)

    # 示例使用 -r0，实际安装保留包或目录中的完整构建号。
    log_info "步骤 0: 确定要安装的 CSV"
    if [ -n "${PKG_SIGNAL_CORRELATION_OPERATOR_URL:-}" ]; then
        csv=$(parse_csv_name_from_package "$PKG_SIGNAL_CORRELATION_OPERATOR_URL")
    else
        csv=$(_operator_csv_from_packagemanifest signal-correlation-operator) || {
            log_error "未找到 signal-correlation-operator 的 PackageManifest，插件包可能未上架"
            return 1
        }
    fi
    log_info "目标 CSV: ${csv}"

    log_info "步骤 1: 查看可用版本"
    output=$(runme run install-operator:check-packagemanifest-versions 2>&1) || {
        log_error "查询版本失败: $output"
        return 1
    }
    expected=$(runme print install-operator:check-packagemanifest-versions-output)
    if ! awk -v csv="$csv" -v header="$(awk 'NR==1 {print $1}' <<<"$expected")" '
        $1 == header { seen=1 }
        $1 == "stable" && $2 == csv { found=1 }
        END { exit !(seen && found) }
    ' <<<"$output"; then
        log_error "版本列表不符，实际输出: $output"
        return 1
    fi

    log_info "步骤 2: 确认目录源"
    output=$(runme run install-operator:confirm-catalogsource 2>&1)
    expected=$(runme print install-operator:confirm-catalogsource-output)
    if ! __cmp_contains "$output" "$expected"; then
        log_error "目录源不符，期待: $expected 实际: $output"
        return 1
    fi

    if _sc_operator_installed; then
        log_warn "Operator 已安装，跳过步骤 3-7，只做验证"
    else
        log_info "步骤 3: 创建命名空间"
        sc_run_block install-operator:create-namespace || return 1

        log_info "步骤 4: 生成 subscription.yaml"
        sc_print_block install-operator:subscription-yaml "$work/subscription.yaml" || return 1
        sed "s/startingCSV: signal-correlation-operator\.v[^ ]*/startingCSV: ${csv}/" \
            "$work/subscription.yaml" > "$work/subscription.yaml.new" || return 1
        mv "$work/subscription.yaml.new" "$work/subscription.yaml" || return 1
        if ! awk -v csv="$csv" '$1 == "startingCSV:" { n++; value=$2 } END { exit !(n == 1 && value == csv) }' "$work/subscription.yaml"; then
            log_error "订阅模板未指定目标 CSV: $csv"
            return 1
        fi
        if sc_global_needs_tolerations; then
            log_info "global 所有节点都带 control-plane 污点，按文档 note 合并容忍度"
            sc_append_spec_overlay "$work/subscription.yaml" \
                "$(runme print install-operator:subscription-tolerations-yaml)" || return 1
        else
            runme print install-operator:subscription-tolerations-yaml >/dev/null
            log_info "global 存在无污点节点，不添加容忍度"
        fi

        log_info "步骤 5: 创建订阅"
        sc_run_block install-operator:apply-subscription "$work" || return 1

        log_info "步骤 6: 等待 InstallPlan"
        sc_run_block install-operator:wait-installplan-pending || return 1

        log_info "步骤 7: 批准 InstallPlan"
        sc_run_block install-operator:approve-installplan || return 1
    fi

    log_info "验证 1: 等待 CSV Succeeded"
    sc_run_block install-operator:wait-csv-succeeded || return 1

    log_info "验证 2: 查看 CSV"
    output=$(runme run install-operator:check-csv 2>&1)
    expected=$(runme print install-operator:check-csv-output)
    if ! awk -v csv="$csv" '
        $1 == csv && /Alauda Container Platform Signal Correlation/ && $NF == "Succeeded" { found=1 }
        END { exit !found }
    ' <<<"$output"; then
        log_error "CSV 状态不符，期待形如: $expected"
        log_error "实际输出: $output"
        return 1
    fi

    rm -rf "$work"
    log_success "=========================================="
    log_success "Signal Correlation Operator 安装测试完成，所有验证通过！"
    log_success "=========================================="
    return 0
}
