import { useEffect, useMemo, useState } from "react";
import {
  Pulse,
  ArrowsClockwise,
  ArrowSquareOut,
  CaretDown,
  CaretLeft,
  Check,
  CheckCircle,
  CircleNotch,
  ClockCounterClockwise,
  Code,
  Command,
  Copy,
  Cube,
  Database,
  Desktop,
  DotsThree,
  DownloadSimple,
  FileText,
  Funnel,
  GearSix,
  Globe,
  HardDrives,
  Key,
  ListMagnifyingGlass,
  LockKey,
  MagnifyingGlass,
  Moon,
  Network,
  Play,
  Plus,
  ShieldCheck,
  SidebarSimple,
  SlidersHorizontal,
  Stop,
  Sun,
  TerminalWindow,
  Trash,
  UploadSimple,
  Warning,
  X,
  XCircle,
} from "@phosphor-icons/react";

const copy = {
  en: {
    locale: "en",
    product: "Capsule",
    hosts: "Hosts",
    allHosts: "All Hosts",
    unhealthy: "Needs attention",
    localRuntime: "Local Runtime",
    snippets: "Command Snippets",
    audit: "Audit Log",
    settings: "Settings",
    vaultUnlocked: "Vault unlocked",
    searchHosts: "Search hosts",
    addHost: "Add Host",
    overview: "Overview",
    docker: "Docker",
    commands: "Commands",
    terminal: "Terminal",
    refresh: "Refresh",
    openTerminal: "Open Terminal",
    healthy: "Healthy",
    offline: "Offline",
    warning: "Warning",
    sampled: "Sampled 2 seconds ago",
    connection: "Connection",
    recentActivity: "Recent activity",
    systemHealth: "System health",
    appearance: "Appearance",
    language: "Language",
    system: "System",
    light: "Light",
    dark: "Dark",
    save: "Save changes",
    cancel: "Cancel",
    confirm: "Confirm and run",
    preview: "Review command",
    close: "Close",
    containers: "Containers",
    images: "Images",
    compose: "Compose",
    volumes: "Volumes",
    networks: "Networks",
    registries: "Registries",
    dashboard: "Dashboard",
    history: "History",
    diagnostics: "Diagnostics",
    runtimeSystem: "System service",
    status: "Status",
    actions: "Actions",
    details: "Details",
    filter: "Filter",
    command: "Command",
    result: "Result",
    run: "Run",
    reconnect: "Reconnect",
    copyDiagnostics: "Copy diagnostics",
  },
  zh: {
    locale: "zh",
    product: "Capsule",
    hosts: "主机",
    allHosts: "全部主机",
    unhealthy: "需要处理",
    localRuntime: "本地运行时",
    snippets: "命令模板",
    audit: "审计日志",
    settings: "设置",
    vaultUnlocked: "凭据库已解锁",
    searchHosts: "搜索主机",
    addHost: "添加主机",
    overview: "概览",
    docker: "Docker",
    commands: "命令",
    terminal: "终端",
    refresh: "刷新",
    openTerminal: "打开终端",
    healthy: "健康",
    offline: "离线",
    warning: "警告",
    sampled: "2 秒前采样",
    connection: "连接信息",
    recentActivity: "最近活动",
    systemHealth: "系统健康",
    appearance: "外观",
    language: "语言",
    system: "跟随系统",
    light: "浅色",
    dark: "深色",
    save: "保存更改",
    cancel: "取消",
    confirm: "确认并执行",
    preview: "检查命令",
    close: "关闭",
    containers: "容器",
    images: "镜像",
    compose: "Compose",
    volumes: "卷",
    networks: "网络",
    registries: "仓库凭据",
    dashboard: "仪表盘",
    history: "历史记录",
    diagnostics: "诊断信息",
    runtimeSystem: "系统服务",
    status: "状态",
    actions: "操作",
    details: "详情",
    filter: "筛选",
    command: "命令",
    result: "结果",
    run: "执行",
    reconnect: "重新连接",
    copyDiagnostics: "复制诊断信息",
  },
};

const L = (t, en, zh) => t.locale === "zh" ? zh : en;

function useOverlayFocus(selector, active) {
  useEffect(() => {
    if (!active) return undefined;
    const opener = document.activeElement;
    const container = document.querySelector(selector);
    const items = () => [...(container?.querySelectorAll("button:not(:disabled), input:not(:disabled), select:not(:disabled), [tabindex]:not([tabindex='-1'])") ?? [])];
    items()[0]?.focus();
    const trapFocus = (event) => {
      if (event.key !== "Tab") return;
      const focusable = items();
      if (!focusable.length) return;
      const first = focusable[0];
      const last = focusable.at(-1);
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
      if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    };
    container?.addEventListener("keydown", trapFocus);
    return () => {
      container?.removeEventListener("keydown", trapFocus);
      if (opener instanceof HTMLElement) opener.focus();
    };
  }, [active, selector]);
}

const hosts = [
  {
    id: "prod-web-01",
    name: "prod-web-01",
    address: "ops@web-01.prod.example.com",
    environment: "Production",
    group: "Web Servers",
    status: "healthy",
    latency: "12 ms",
    cpu: 42,
    memory: 61,
    disk: 61,
    uptime: "18d 4h",
  },
  {
    id: "prod-db-01",
    name: "prod-db-01",
    address: "dba@db-01.prod.example.com",
    environment: "Production",
    group: "Databases",
    status: "warning",
    latency: "38 ms",
    cpu: 68,
    memory: 84,
    disk: 76,
    uptime: "41d 9h",
  },
  {
    id: "staging-api",
    name: "staging-api",
    address: "deploy@api.staging.example.com",
    environment: "Staging",
    group: "API",
    status: "healthy",
    latency: "23 ms",
    cpu: 28,
    memory: 46,
    disk: 37,
    uptime: "6d 2h",
  },
  {
    id: "homelab-nas",
    name: "homelab-nas",
    address: "admin@192.168.1.40",
    environment: "Homelab",
    group: "Storage",
    status: "offline",
    latency: "—",
    cpu: null,
    memory: null,
    disk: null,
    uptime: "—",
  },
];

const containerRows = [
  { name: "nginx-proxy", image: "nginx:1.27", status: "Running", cpu: "0.8%", memory: "84 MB", ports: "80, 443", age: "18d" },
  { name: "api-gateway", image: "capsule/api:2.8.4", status: "Running", cpu: "12.4%", memory: "486 MB", ports: "8080", age: "6d" },
  { name: "redis-cache", image: "redis:7.4", status: "Running", cpu: "1.2%", memory: "224 MB", ports: "6379", age: "31d" },
  { name: "legacy-worker", image: "capsule/worker:1.9", status: "Restarting", cpu: "—", memory: "—", ports: "—", age: "4m" },
];

const localContainerRows = [
  { name: "dev-api", image: "capsule/dev-api:latest", status: "Running", cpu: "3.1%", memory: "286 MB", ports: "3000", age: "42m" },
  { name: "docs-preview", image: "nginx:1.27", status: "Running", cpu: "0.2%", memory: "46 MB", ports: "8080", age: "2h" },
  { name: "test-postgres", image: "postgres:17", status: "Running", cpu: "1.8%", memory: "412 MB", ports: "5432", age: "1d" },
];

const activities = [
  { icon: Pulse, title: "Host probe completed", detail: "CPU, memory, disk, and uptime refreshed", time: "2s ago", tone: "success" },
  { icon: Cube, title: "Docker inventory refreshed", detail: "4 containers · 9 images · 2 Compose projects", time: "18s ago", tone: "neutral" },
  { icon: Command, title: "Command succeeded", detail: "systemctl status nginx · exit 0 · 142 ms", time: "12m ago", tone: "success" },
  { icon: ShieldCheck, title: "Known host verified", detail: "ED25519 fingerprint matched", time: "2h ago", tone: "neutral" },
];

const localizedActivities = (t) => t.locale === "zh" ? [
  { icon: Pulse, title: "主机探测完成", detail: "CPU、内存、磁盘与运行时间已刷新", time: "2 秒前", tone: "success" },
  { icon: Cube, title: "Docker 清单已刷新", detail: "4 个容器 · 9 个镜像 · 2 个 Compose 项目", time: "18 秒前", tone: "neutral" },
  { icon: Command, title: "命令执行成功", detail: "systemctl status nginx · 退出码 0 · 142 毫秒", time: "12 分钟前", tone: "success" },
  { icon: ShieldCheck, title: "已验证主机密钥", detail: "ED25519 指纹匹配", time: "2 小时前", tone: "neutral" },
] : activities;

const navItems = [
  { id: "hosts", label: "hosts", icon: Desktop },
  { id: "local", label: "localRuntime", icon: Cube },
  { id: "snippets", label: "snippets", icon: Code },
  { id: "audit", label: "audit", icon: ClockCounterClockwise },
  { id: "settings", label: "settings", icon: GearSix },
];

const hostTabs = [
  { id: "overview", label: "overview", icon: Pulse },
  { id: "docker", label: "docker", icon: Cube },
  { id: "commands", label: "commands", icon: Command },
  { id: "terminal", label: "terminal", icon: TerminalWindow },
  { id: "audit", label: "audit", icon: ClockCounterClockwise },
];

function IconButton({ label, children, onClick, active = false, danger = false }) {
  return (
    <button className={`icon-button ${active ? "is-active" : ""} ${danger ? "is-danger" : ""}`} aria-label={label} title={label} onClick={onClick}>
      {children}
    </button>
  );
}

function Button({ children, icon: Icon, variant = "secondary", onClick, disabled = false, type = "button", ariaLabel }) {
  return (
    <button type={type} className={`button button--${variant}`} aria-label={ariaLabel ?? (typeof children === "string" ? children : undefined)} onClick={onClick} disabled={disabled}>
      {Icon ? <Icon size={16} weight="bold" /> : null}
      <span>{children}</span>
    </button>
  );
}

function StatusPill({ status, children }) {
  const label = children ?? status;
  return <span className={`status-pill status-pill--${status}`}><span className="status-dot" />{label}</span>;
}

function Metric({ label, value, detail, progress, status = "neutral" }) {
  return (
    <div className="metric">
      <div className="metric__label">{label}</div>
      <div className="metric__value">{value}</div>
      {progress != null ? <div className="progress"><span className={`progress__fill progress__fill--${status}`} style={{ width: `${Math.min(progress, 100)}%` }} /></div> : null}
      <div className="metric__detail">{detail}</div>
    </div>
  );
}

function SectionHeader({ title, detail, action }) {
  return (
    <div className="section-header">
      <div><h2>{title}</h2>{detail ? <p>{detail}</p> : null}</div>
      {action}
    </div>
  );
}

function EmptyState({ icon: Icon = ListMagnifyingGlass, title, detail, action }) {
  return (
    <div className="empty-state">
      <span className="empty-state__icon"><Icon size={24} /></span>
      <h3>{title}</h3>
      <p>{detail}</p>
      {action}
    </div>
  );
}

function Field({ label, value, onChange, placeholder, mono = false, type = "text", children }) {
  return (
    <label className="field">
      <span className="field__label">{label}</span>
      {children ?? <input className={`input ${mono ? "is-mono" : ""}`} type={type} value={value} placeholder={placeholder} onChange={(event) => onChange?.(event.target.value)} />}
    </label>
  );
}

function Segmented({ options, value, onChange, ariaLabel }) {
  return (
    <div className="segmented" role="group" aria-label={ariaLabel}>
      {options.map((option) => (
        <button key={option.value} className={value === option.value ? "is-selected" : ""} onClick={() => onChange(option.value)}>
          {option.icon ? <option.icon size={15} /> : null}{option.label}
        </button>
      ))}
    </div>
  );
}

function Toggle({ checked, onChange, label, detail }) {
  return (
    <button className="toggle-row" role="switch" aria-checked={checked} onClick={() => onChange(!checked)}>
      <span><strong>{label}</strong>{detail ? <small>{detail}</small> : null}</span>
      <span className={`toggle ${checked ? "is-on" : ""}`}><span /></span>
    </button>
  );
}

function Modal({ title, subtitle, children, onClose, footer, size = "medium" }) {
  useOverlayFocus(".modal[role='dialog']", true);
  return (
    <div className="modal-backdrop" role="presentation" onMouseDown={(event) => { if (event.target === event.currentTarget) onClose?.(); }}>
      <section className={`modal modal--${size}`} role="dialog" aria-modal="true" aria-label={title}>
        <header className="modal__header"><div><h2>{title}</h2>{subtitle ? <p>{subtitle}</p> : null}</div><IconButton label="Close" onClick={onClose}><X size={18} /></IconButton></header>
        <div className="modal__body">{children}</div>
        {footer ? <footer className="modal__footer">{footer}</footer> : null}
      </section>
    </div>
  );
}

function Toast({ message, onClose }) {
  useEffect(() => {
    const timer = window.setTimeout(onClose, 2600);
    return () => window.clearTimeout(timer);
  }, [onClose]);
  return <div className="toast" role="status" aria-live="polite"><CheckCircle size={17} weight="fill" />{message}</div>;
}

function AppSidebar({ active, setActive, lang, t, collapsed, setCollapsed, openVault, inertState = false }) {
  return (
    <aside className={`app-sidebar ${collapsed ? "is-collapsed" : ""}`} inert={inertState}>
      <div className="brand-row">
        <span className="brand-mark"><Cube size={20} weight="duotone" /></span>
        <span className="brand-name">{t.product}</span>
        <IconButton label={L(t,"Toggle sidebar","切换侧边栏")} onClick={() => setCollapsed(!collapsed)}><SidebarSimple size={17} /></IconButton>
      </div>
      <nav className="primary-nav" aria-label={L(t,"Primary","主导航")}>
        {navItems.map((item) => (
          <button key={item.id} className={active === item.id ? "is-active" : ""} onClick={() => setActive(item.id)} title={t[item.label]}>
            <item.icon size={18} weight={active === item.id ? "fill" : "regular"} /><span>{t[item.label]}</span>
          </button>
        ))}
      </nav>
      <div className="sidebar-footer">
        <button className="vault-state" onClick={openVault}><span className="vault-state__dot" /><span>{t.vaultUnlocked}</span><CaretDown size={13} /></button>
        <div className="sidebar-meta"><span>Capsule 0.8</span><span>{lang === "en" ? "English" : "简体中文"}</span></div>
      </div>
    </aside>
  );
}

function HostRail({ selected, setSelected, filter, setFilter, t, hidden, onAdd, onClose }) {
  useOverlayFocus(".host-rail", !hidden && window.innerWidth <= 760);
  const filteredHosts = hosts.filter((host) => `${host.name} ${host.address} ${host.group}`.toLowerCase().includes(filter.toLowerCase()));
  return (
    <aside className={`host-rail ${hidden ? "is-hidden" : ""}`}>
      <header className="rail-header"><div><p className="eyebrow">{t.hosts}</p><h1>{t.allHosts}</h1></div><div className="rail-actions"><Button icon={Plus} variant="primary" onClick={onAdd}>{t.addHost}</Button><span className="rail-close"><IconButton label={t.close} onClick={onClose}><X size={17} /></IconButton></span></div></header>
      <div className="search-field"><MagnifyingGlass size={16} /><input value={filter} placeholder={t.searchHosts} onChange={(event) => setFilter(event.target.value)} /><kbd>⌘K</kbd></div>
      <div className="rail-filter-row"><button className="is-active">{t.allHosts}<span>4</span></button><button>{t.unhealthy}<span>2</span></button></div>
      <div className="host-list">
        {filteredHosts.map((host) => (
          <button key={host.id} className={`host-row ${selected === host.id ? "is-selected" : ""}`} onClick={() => setSelected(host.id)}>
            <span className={`host-row__status host-row__status--${host.status}`} />
            <span className="host-row__main"><strong>{host.name}</strong><small>{host.address}</small><span>{host.environment} · {host.group}</span></span>
            <span className="host-row__meta"><StatusPill status={host.status}>{host.status === "healthy" ? t.healthy : host.status === "offline" ? t.offline : t.warning}</StatusPill><small>{host.latency}</small></span>
          </button>
        ))}
      </div>
    </aside>
  );
}

function HostHeader({ host, tab, setTab, t, setModal, setToast, railHidden, showRail }) {
  return (
    <>
      <header className="detail-header">
        <div className="detail-identity">
          {railHidden ? <IconButton label={L(t,"Show hosts","显示主机列表")} onClick={showRail}><CaretLeft size={17} /></IconButton> : null}
          <span className={`host-avatar host-avatar--${host.status}`}><HardDrives size={20} weight="duotone" /></span>
          <div><div className="identity-title"><h1>{host.name}</h1><StatusPill status={host.status}>{host.status === "healthy" ? t.healthy : host.status === "offline" ? t.offline : t.warning}</StatusPill></div><p><span className="mono">{host.address}</span><span>·</span><span>{host.environment}</span><span>·</span><span>{host.group}</span></p></div>
        </div>
        <div className="header-actions">
          <Button icon={ArrowsClockwise} onClick={() => setToast(t.sampled)}>{t.refresh}</Button>
          <Button icon={TerminalWindow} variant="primary" onClick={() => setTab("terminal")}>{t.openTerminal}</Button>
          <IconButton label={L(t,"More actions","更多操作")} onClick={() => setModal("host-more")}><DotsThree size={19} weight="bold" /></IconButton>
        </div>
      </header>
      <nav className="detail-tabs" aria-label={L(t,"Host workspace","主机工作区")}>
        {hostTabs.map((item) => <button key={item.id} aria-label={t[item.label]} className={tab === item.id ? "is-active" : ""} onClick={() => setTab(item.id)}><item.icon size={16} /><span>{t[item.label]}</span></button>)}
      </nav>
    </>
  );
}

function OverviewView({ host, t }) {
  const localizedEvents = localizedActivities(t);
  return (
    <div className="content-scroll">
      <section className="status-strip">
        <div className="status-strip__lead"><StatusPill status={host.status}>{host.status === "healthy" ? t.healthy : host.status === "offline" ? t.offline : t.warning}</StatusPill><div><strong>{host.status === "healthy" ? L(t,"All checks are within expected range","所有检查均在预期范围内") : host.status === "offline" ? L(t,"Host cannot be reached","无法连接主机") : L(t,"One resource needs attention","有一个资源需要处理")}</strong><span>{t.sampled} · {L(t,"next background refresh in 4m 58s","下次后台刷新还有 4 分 58 秒")}</span></div></div>
        <span className="freshness"><span />{L(t,"Live","实时")}</span>
      </section>
      <section className="metrics-section">
        <SectionHeader title={t.systemHealth} detail={L(t,"Latest verified SSH probe · Last-known data is always labelled","最近一次已验证的 SSH 探测 · 历史数据始终明确标注")}/>
        <div className="metric-grid">
          <Metric label={L(t,"Latency","延迟")} value={host.latency} detail={L(t,"TCP + SSH handshake","TCP + SSH 握手")} status="success" progress={host.status === "offline" ? 0 : 18} />
          <Metric label="CPU" value={host.cpu == null ? "—" : `${host.cpu}%`} detail={L(t,"8 logical cores","8 个逻辑核心")} progress={host.cpu ?? 0} status={host.cpu > 75 ? "warning" : "success"} />
          <Metric label={L(t,"Memory","内存")} value={host.memory == null ? "—" : `${host.memory}%`} detail={host.memory == null ? L(t,"Not available","不可用") : L(t,"9.8 GB of 16 GB","已用 9.8 GB，共 16 GB")} progress={host.memory ?? 0} status={host.memory > 80 ? "warning" : "success"} />
          <Metric label={L(t,"Root disk","根磁盘")} value={host.disk == null ? "—" : `${host.disk}%`} detail={host.disk == null ? L(t,"Not available","不可用") : L(t,"78 GB of 128 GB","已用 78 GB，共 128 GB")} progress={host.disk ?? 0} status={host.disk > 85 ? "danger" : "success"} />
          <Metric label={L(t,"Uptime","运行时间")} value={host.uptime} detail={L(t,"Since last restart","自上次重启以来")} progress={42} status="neutral" />
        </div>
      </section>
      <div className="overview-grid">
        <section className="surface-panel connection-panel">
          <SectionHeader title={t.connection} detail={L(t,"Bound identity and trust state","已绑定的身份与信任状态")}/>
          <dl className="fact-list">
            <div><dt>{L(t,"Host","主机")}</dt><dd className="mono">web-01.prod.example.com</dd></div>
            <div><dt>{L(t,"User","用户")}</dt><dd className="mono">ops</dd></div>
            <div><dt>{L(t,"Port","端口")}</dt><dd className="mono">22</dd></div>
            <div><dt>{L(t,"Credential","凭据")}</dt><dd>{L(t,"Production deploy key","生产部署密钥")}</dd></div>
            <div><dt>{L(t,"Known host","主机密钥")}</dt><dd><CheckCircle size={15} weight="fill" className="text-success" />{L(t,"ED25519 verified","ED25519 已验证")}</dd></div>
            <div><dt>{L(t,"Default path","默认路径")}</dt><dd className="mono">/srv/www</dd></div>
          </dl>
        </section>
        <section className="surface-panel activity-panel">
          <SectionHeader title={t.recentActivity} detail={L(t,"Local, redacted operational events","本地保存的脱敏操作事件")} action={<button className="text-button">{L(t,"View all","查看全部")}</button>} />
          <div className="activity-list">
            {localizedEvents.map(({ icon: Icon, title, detail, time, tone }) => <div className="activity-row" key={title}><span className={`activity-icon activity-icon--${tone}`}><Icon size={16} /></span><span><strong>{title}</strong><small>{detail}</small></span><time>{time}</time></div>)}
          </div>
        </section>
      </div>
    </div>
  );
}

function DockerView({ t, setModal, setToast }) {
  const [scope, setScope] = useState("containers");
  const [selected, setSelected] = useState(containerRows[0]);
  const [inspectorVisible, setInspectorVisible] = useState(true);
  useOverlayFocus(".inspector", inspectorVisible && window.innerWidth <= 960);
  return (
    <div className="workspace-split">
      <main className="workspace-main" inert={inspectorVisible && window.innerWidth <= 960}>
        <div className="workspace-toolbar">
          <Segmented ariaLabel={L(t,"Docker resources","Docker 资源")} value={scope} onChange={setScope} options={[
            { value: "containers", label: t.containers }, { value: "images", label: t.images }, { value: "compose", label: t.compose },
          ]} />
          <div className="toolbar-spacer" />
          <span className="sample-label">Docker 27.5.1 · Compose 2.32.4 · {t.sampled}</span>
          <IconButton label={t.filter}><Funnel size={17} /></IconButton>
          <Button icon={Plus} variant="primary" onClick={() => setModal("docker-run")}>{L(t,"Run container","运行容器")}</Button>
        </div>
        {scope === "containers" ? (
          <div className="data-table-wrap">
            <table className="data-table"><thead><tr><th>{L(t,"Name","名称")}</th><th>{L(t,"Image","镜像")}</th><th>{t.status}</th><th>CPU</th><th>{L(t,"Memory","内存")}</th><th>{L(t,"Ports","端口")}</th><th>{L(t,"Age","创建时长")}</th></tr></thead><tbody>
              {containerRows.map((row) => <tr key={row.name} className={selected.name === row.name ? "is-selected" : ""} onClick={() => { setSelected(row); setInspectorVisible(true); }}><td><span className="resource-name"><Cube size={16} weight="duotone" />{row.name}</span></td><td className="mono cell-muted">{row.image}</td><td><StatusPill status={row.status === "Running" ? "healthy" : "warning"}>{row.status === "Running" ? L(t,"Running","运行中") : L(t,"Restarting","重启中")}</StatusPill></td><td>{row.cpu}</td><td>{row.memory}</td><td className="mono">{row.ports}</td><td>{row.age}</td></tr>)}
            </tbody></table>
          </div>
        ) : scope === "images" ? <ImageTable t={t} setToast={setToast} /> : <ComposeTable t={t} />}
      </main>
      {inspectorVisible ? <aside className="inspector">
        <header className="inspector__header"><div><p className="eyebrow">{t.details}</p><h2>{selected.name}</h2></div><IconButton label={L(t,"Close inspector","关闭详情面板")} onClick={() => setInspectorVisible(false)}><X size={17} /></IconButton></header>
        <div className="inspector__body">
          <div className="inspector-status"><StatusPill status={selected.status === "Running" ? "healthy" : "warning"}>{selected.status === "Running" ? L(t,"Running","运行中") : L(t,"Restarting","重启中")}</StatusPill><span className="mono">e4d9…a2f1</span></div>
          <dl className="compact-facts"><div><dt>{L(t,"Image","镜像")}</dt><dd className="mono">{selected.image}</dd></div><div><dt>{L(t,"Created","创建时间")}</dt><dd>{selected.age} {L(t,"ago","前")}</dd></div><div><dt>{L(t,"Restart policy","重启策略")}</dt><dd>unless-stopped</dd></div><div><dt>{L(t,"Compose project","Compose 项目")}</dt><dd>web-stack</dd></div></dl>
          <div className="inspector-section"><h3>{L(t,"Live usage","实时用量")}</h3><div className="usage-pair"><Metric label="CPU" value={selected.cpu} progress={selected.cpu === "—" ? 0 : parseInt(selected.cpu)} detail={L(t,"of 2 cores","共 2 核")} /><Metric label={L(t,"Memory","内存")} value={selected.memory} progress={selected.memory === "—" ? 0 : 47} detail={L(t,"of 1 GB","共 1 GB")} /></div></div>
          <div className="inspector-section"><div className="mini-header"><h3>{L(t,"Recent logs","最近日志")}</h3><button className="text-button">{L(t,"Open logs","打开日志")}</button></div><pre className="log-box">{selected.status === "Restarting" ? "20:03:12 worker exited with code 1\n20:03:13 restart backoff 8s\n20:03:21 connecting to queue…" : "20:02:54 GET /health 200 3ms\n20:02:57 upstream ready\n20:03:02 GET /api/status 200 8ms"}</pre></div>
        </div>
        <footer className="inspector__footer"><Button icon={Stop} variant="danger" onClick={() => setModal("destructive")}>{L(t,"Stop","停止")}</Button><Button icon={ArrowsClockwise} onClick={() => setModal("destructive")}>{L(t,"Restart","重启")}</Button><Button icon={TerminalWindow} variant="primary">{L(t,"Open shell","打开 Shell")}</Button></footer>
      </aside> : null}
    </div>
  );
}

function ImageTable({ t, setToast }) {
  const rows = [
    ["capsule/api", "2.8.4", "412 MB", "6d ago"], ["nginx", "1.27", "192 MB", "18d ago"], ["redis", "7.4", "149 MB", "31d ago"], ["postgres", "17", "431 MB", "41d ago"],
  ];
  return <div className="data-table-wrap"><table className="data-table"><thead><tr><th>{L(t,"Repository","仓库")}</th><th>{L(t,"Tag","标签")}</th><th>{L(t,"Size","大小")}</th><th>{L(t,"Created","创建时间")}</th><th /></tr></thead><tbody>{rows.map((row) => <tr key={row.join()}><td><span className="resource-name"><Database size={16} />{row[0]}</span></td><td className="mono">{row[1]}</td><td>{row[2]}</td><td>{row[3]}</td><td><IconButton label={L(t,"Copy reference","复制引用")} onClick={() => setToast(L(t,"Image reference copied","镜像引用已复制"))}><Copy size={16} /></IconButton></td></tr>)}</tbody></table></div>;
}

function ComposeTable({ t }) {
  return <div className="data-table-wrap"><table className="data-table"><thead><tr><th>{L(t,"Project","项目")}</th><th>{L(t,"State","状态")}</th><th>{L(t,"Services","服务")}</th><th>{t.containers}</th><th>{L(t,"Config","配置")}</th></tr></thead><tbody><tr><td><span className="resource-name"><Cube size={16} />web-stack</span></td><td><StatusPill status="healthy">{L(t,"Running","运行中")}</StatusPill></td><td>3</td><td>{L(t,"3 running","3 个运行中")}</td><td className="mono">/srv/www/compose.yml</td></tr><tr><td><span className="resource-name"><Cube size={16} />monitoring</span></td><td><StatusPill status="warning">{L(t,"Partial","部分运行")}</StatusPill></td><td>4</td><td>{L(t,"3 running · 1 stopped","3 个运行中 · 1 个已停止")}</td><td className="mono">/opt/monitoring/compose.yml</td></tr></tbody></table></div>;
}

function CommandsView({ t, setModal }) {
  const [source, setSource] = useState("manual");
  const [command, setCommand] = useState("systemctl status nginx --no-pager");
  return (
    <div className="content-scroll narrow-content">
      <SectionHeader title={L(t,"Remote Command","远程命令")} detail={L(t,"One immutable, bounded SSH exec request. Preview and execution always use the same request.","每次只执行一个不可变且有边界的 SSH 请求；预览与执行始终使用同一请求。")} />
      <section className="command-composer surface-panel">
        <div className="composer-toolbar"><Segmented value={source} onChange={setSource} ariaLabel={L(t,"Command source","命令来源")} options={[{ value: "manual", label: L(t,"Manual","手动输入") }, { value: "snippet", label: L(t,"Snippet","命令模板") }]} /><span className="risk-label"><ShieldCheck size={15} />{L(t,"Risk is derived from the final request","风险级别由最终请求计算")}</span></div>
        {source === "snippet" ? <Field label={L(t,"Snippet","命令模板")}><select className="select"><option>{L(t,"Check service status","检查服务状态")}</option><option>{L(t,"Package updates available","检查可用软件更新")}</option><option>{L(t,"Disk usage report","磁盘用量报告")}</option></select></Field> : null}
        <Field label={t.command} value={command} onChange={setCommand} mono />
        <div className="form-grid form-grid--3"><Field label={L(t,"Timeout","超时")}><select className="select"><option>{L(t,"120 seconds","120 秒")}</option><option>{L(t,"60 seconds","60 秒")}</option><option>{L(t,"300 seconds","300 秒")}</option></select></Field><Field label={L(t,"Stdout limit","标准输出上限")}><select className="select"><option>1 MiB</option><option>512 KiB</option></select></Field><Field label={L(t,"Stderr limit","错误输出上限")}><select className="select"><option>1 MiB</option><option>512 KiB</option></select></Field></div>
        <div className="composer-footer"><span><LockKey size={15} />{L(t,"Secrets stay in memory and are never shown in output history.","秘密仅保留在内存中，绝不会出现在输出历史里。")}</span><Button variant="primary" icon={ShieldCheck} onClick={() => setModal("command-preview")} disabled={!command.trim()}>{t.preview}</Button></div>
      </section>
      <section className="surface-panel result-panel"><SectionHeader title={L(t,"Last result","上次结果")} detail={L(t,"12 Jul 2026, 19:51 · exit 0 · 142 ms","2026 年 7 月 12 日 19:51 · 退出码 0 · 142 毫秒")} action={<StatusPill status="healthy">{L(t,"Verified","已验证")}</StatusPill>} /><pre className="output-block">● nginx.service - A high performance web server\n   Loaded: loaded (/lib/systemd/system/nginx.service; enabled)\n   Active: active (running) since Fri 2026-06-24 15:44:18 UTC</pre></section>
    </div>
  );
}

function TerminalView({ t, setModal }) {
  const [connected, setConnected] = useState(true);
  return (
    <div className="terminal-workspace">
      <header className="terminal-toolbar"><div><StatusPill status={connected ? "healthy" : "offline"}>{connected ? L(t,"Connected","已连接") : L(t,"Disconnected","已断开")}</StatusPill><span className="mono">ops@prod-web-01 · xterm-256color · 120×36</span></div><div><Button icon={ArrowSquareOut} onClick={() => setModal("handoff")}>{L(t,"Open in Terminal.app","在 Terminal.app 中打开")}</Button><Button icon={connected ? Stop : ArrowsClockwise} variant={connected ? "danger" : "primary"} onClick={() => setConnected(!connected)}>{connected ? L(t,"Disconnect","断开连接") : t.reconnect}</Button></div></header>
      <div className="terminal-screen" tabIndex={0} aria-label={L(t,"Interactive SSH terminal","交互式 SSH 终端")}><p className="terminal-muted">Last login: Sun Jul 12 19:42:09 2026 from 10.0.0.12</p><p><span className="terminal-user">ops@prod-web-01</span>:<span className="terminal-path">/srv/www</span>$ uptime</p><p>20:06:21 up 18 days, 4:22, 2 users, load average: 0.28, 0.31, 0.26</p><p><span className="terminal-user">ops@prod-web-01</span>:<span className="terminal-path">/srv/www</span>$ docker ps --format &apos;table &#123;&#123;.Names&#125;&#125;\t&#123;&#123;.Status&#125;&#125;&apos;</p><p>NAMES&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;STATUS</p><p>nginx-proxy&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;Up 18 days (healthy)</p><p>api-gateway&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;Up 6 days (healthy)</p><p>redis-cache&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;Up 31 days (healthy)</p><p><span className="terminal-user">ops@prod-web-01</span>:<span className="terminal-path">/srv/www</span>$ <span className="cursor" /></p></div>
      <footer className="terminal-footer"><span>{L(t,"Session input and output are not persisted","会话输入与输出不会持久化")}</span><span>UTF-8 · PTY · <button onClick={() => setModal("paste")}>{L(t,"Paste safety on","粘贴保护已开启")}</button></span></footer>
    </div>
  );
}

function HostAuditView({ t }) {
  return <div className="content-scroll"><SectionHeader title={L(t,"Host Audit","主机审计")} detail={L(t,"Redacted events for prod-web-01 only","仅显示 prod-web-01 的脱敏事件")} action={<Button icon={DownloadSimple}>{L(t,"Export filtered","导出筛选结果")}</Button>} /><AuditTable compact t={t} /></div>;
}

function LocalRuntimeView({ t, setModal }) {
  const [section, setSection] = useState("dashboard");
  const [navVisible, setNavVisible] = useState(true);
  useOverlayFocus(".subnav", navVisible && window.innerWidth <= 760);
  const items = [
    ["dashboard", t.dashboard, Pulse], ["containers", t.containers, Cube], ["images", t.images, Database], ["volumes", t.volumes, HardDrives], ["networks", t.networks, Network], ["registries", t.registries, Key], ["system", t.runtimeSystem, GearSix], ["history", t.history, ClockCounterClockwise], ["diagnostics", t.diagnostics, FileText],
  ];
  useEffect(() => {
    const closeOnEscape = (event) => { if (event.key === "Escape" && window.innerWidth <= 760) setNavVisible(false); };
    window.addEventListener("keydown", closeOnEscape);
    return () => window.removeEventListener("keydown", closeOnEscape);
  }, []);

  return (
    <div className="standalone-workspace">
      {navVisible ? <button className="drawer-scrim" aria-label={t.close} onClick={() => setNavVisible(false)} /> : null}
      <aside className={`subnav ${navVisible ? "" : "is-hidden"}`}><header><div><p className="eyebrow">Apple container</p><h1>{t.localRuntime}</h1><span className="subnav-status"><span />{L(t,"Service running","服务运行中")}</span></div><span className="rail-close"><IconButton label={t.close} onClick={() => setNavVisible(false)}><X size={17} /></IconButton></span></header><nav>{items.map(([id, label, Icon]) => <button key={id} className={section === id ? "is-active" : ""} onClick={() => { setSection(id); if (window.innerWidth <= 760) setNavVisible(false); }}><Icon size={17} /><span>{label}</span>{id === "containers" ? <em>3</em> : null}</button>)}</nav><footer><span>CLI 1.1.0</span><span>12 Jul 2026, 20:01</span></footer></aside>
      <main className="standalone-content" inert={navVisible && window.innerWidth <= 760}>
        <header className="standalone-header"><div className="standalone-title"><IconButton label={L(t,"Show local runtime navigation","显示本地运行时导航")} onClick={() => setNavVisible(true)}><SidebarSimple size={17} /></IconButton><div><p className="eyebrow">{t.localRuntime}</p><h1>{items.find((item) => item[0] === section)?.[1]}</h1></div></div><div><Button icon={ArrowsClockwise}>{t.refresh}</Button>{section === "dashboard" ? <Button icon={Plus} variant="primary" onClick={() => setModal("local-run")}>{L(t,"Run container","运行容器")}</Button> : null}</div></header>
        {section === "dashboard" ? <RuntimeDashboard t={t} /> : <RuntimeSection section={section} t={t} setModal={setModal} />}
      </main>
    </div>
  );
}

function RuntimeDashboard({ t }) {
  const runtimeActivities = t.locale === "zh" ? [
    { icon: Pulse, title: "运行时探测完成", detail: "CLI、服务与能力状态已刷新", time: "2 秒前", tone: "success" },
    { icon: Cube, title: "资源清单已刷新", detail: "3 个容器 · 7 个镜像 · 2 个卷", time: "18 秒前", tone: "neutral" },
    { icon: Command, title: "本地操作成功", detail: "container system status · 退出码 0 · 91 毫秒", time: "12 分钟前", tone: "success" },
  ] : [
    { icon: Pulse, title: "Runtime probe completed", detail: "CLI, service, and capability state refreshed", time: "2s ago", tone: "success" },
    { icon: Cube, title: "Resource inventory refreshed", detail: "3 containers · 7 images · 2 volumes", time: "18s ago", tone: "neutral" },
    { icon: Command, title: "Local action succeeded", detail: "container system status · exit 0 · 91 ms", time: "12m ago", tone: "success" },
  ];
  return <div className="content-scroll"><section className="runtime-summary"><div><StatusPill status="healthy">{L(t,"Ready","就绪")}</StatusPill><h2>{L(t,"Local runtime is available","本地运行时可用")}</h2><p>{L(t,"CLI, service, and resource capabilities were verified from current system truth.","CLI、服务与资源能力均已通过当前系统真值验证。")}</p></div><dl><div><dt>CLI</dt><dd className="mono">1.1.0</dd></div><div><dt>{L(t,"Service","服务")}</dt><dd>{L(t,"running","运行中")}</dd></div><div><dt>{L(t,"Architecture","架构")}</dt><dd>arm64</dd></div><div><dt>{L(t,"Capability schema","能力模型")}</dt><dd className="mono">v1</dd></div></dl></section><div className="runtime-grid"><Metric label={t.containers} value="3" detail={L(t,"3 running","3 个运行中")} progress={60} /><Metric label={t.images} value="7" detail={L(t,"1.8 GB total","共 1.8 GB")} progress={42} /><Metric label={t.volumes} value="2" detail={L(t,"12.4 GB allocated","已分配 12.4 GB")} progress={35} /><Metric label={t.networks} value="2" detail={L(t,"1 built-in","1 个内置网络")} progress={25} /></div><section className="surface-panel"><SectionHeader title={t.recentActivity} detail={L(t,"Typed local actions. Raw output and secrets are excluded.","仅记录类型化本地操作；原始输出与秘密始终排除。")}/><div className="activity-list">{runtimeActivities.map(({ icon: Icon, title, detail, time, tone }) => <div className="activity-row" key={title}><span className={`activity-icon activity-icon--${tone}`}><Icon size={16} /></span><span><strong>{title}</strong><small>{detail}</small></span><time>{time}</time></div>)}</div></section></div>;
}

function RuntimeSection({ section, t, setModal }) {
  if (section === "system") return <div className="content-scroll narrow-content"><section className="surface-panel"><SectionHeader title={t.runtimeSystem} detail={L(t,"High-impact operations require a fresh plan and explicit confirmation.","高影响操作必须重新生成计划并明确确认。")} action={<StatusPill status="healthy">{L(t,"Running","运行中")}</StatusPill>} /><dl className="fact-list"><div><dt>{L(t,"Service","服务")}</dt><dd>container-apiserver</dd></div><div><dt>{L(t,"State","状态")}</dt><dd>{L(t,"running","运行中")}</dd></div><div><dt>{L(t,"Binary","可执行文件")}</dt><dd className="mono">/usr/local/bin/container</dd></div><div><dt>{L(t,"CLI version","CLI 版本")}</dt><dd className="mono">1.1.0</dd></div><div><dt>{L(t,"Kernel readiness","内核就绪状态")}</dt><dd><CheckCircle size={15} className="text-success" />{L(t,"Ready","就绪")}</dd></div></dl><div className="danger-zone"><div><strong>{L(t,"Stop system service","停止系统服务")}</strong><span>{L(t,"Running containers will be interrupted. This action does not remove resources.","正在运行的容器会被中断；此操作不会删除资源。")}</span></div><Button variant="danger" onClick={() => setModal("destructive")}>{L(t,"Review stop","检查停止操作")}</Button></div></section></div>;
  if (section === "history") return <div className="content-scroll"><AuditTable local t={t} /></div>;
  if (section === "diagnostics") return <div className="content-scroll narrow-content"><section className="surface-panel"><SectionHeader title={L(t,"Privacy-safe diagnostics","隐私安全诊断")} detail={L(t,"Preview the allowlisted summary before choosing a destination.","选择导出位置前，先预览白名单内的诊断摘要。")} /><div className="diagnostics-preview"><CheckCircle size={19} weight="fill" /><div><strong>{L(t,"Ready to export","可导出")}</strong><p>{L(t,"Includes CLI, capability, service, resource counts, timestamps, and redacted outcome summaries.","包含 CLI、能力、服务、资源数量、时间戳与脱敏结果摘要。")}</p></div></div><div className="excluded-list"><strong>{L(t,"Always excluded","始终排除")}</strong><span>{L(t,"Host names and IP addresses","主机名与 IP 地址")}</span><span>{L(t,"Paths and raw commands","路径与原始命令")}</span><span>{L(t,"Secrets and registry passwords","秘密与仓库密码")}</span><span>{L(t,"stdout, stderr, and inspect payloads","标准输出、错误输出与 inspect 内容")}</span></div><Button icon={DownloadSimple} variant="primary">{L(t,"Export diagnostics","导出诊断信息")}</Button></section></div>;
  if (section === "containers") return <div className="content-scroll"><div className="page-toolbar inline-toolbar"><div className="search-field"><MagnifyingGlass size={16} /><input placeholder={L(t,"Filter local containers","筛选本地容器")} /></div><Button icon={Funnel}>{t.filter}</Button><Button icon={Plus} variant="primary" onClick={() => setModal("local-run")}>{L(t,"Run container","运行容器")}</Button></div><div className="data-table-wrap surface-panel"><table className="data-table"><thead><tr><th>{L(t,"Name","名称")}</th><th>{L(t,"Image","镜像")}</th><th>{t.status}</th><th>CPU</th><th>{L(t,"Memory","内存")}</th><th>{L(t,"Ports","端口")}</th><th>{L(t,"Age","创建时长")}</th></tr></thead><tbody>{localContainerRows.map((row) => <tr key={row.name}><td><span className="resource-name"><Cube size={16} />{row.name}</span></td><td className="mono cell-muted">{row.image}</td><td><StatusPill status="healthy">{L(t,"Running","运行中")}</StatusPill></td><td>{row.cpu}</td><td>{row.memory}</td><td className="mono">{row.ports}</td><td>{row.age}</td></tr>)}</tbody></table></div></div>;
  if (section === "images") return <div className="content-scroll"><div className="page-toolbar inline-toolbar"><div className="search-field"><MagnifyingGlass size={16} /><input placeholder={L(t,"Filter local images","筛选本地镜像")} /></div><Button icon={Funnel}>{t.filter}</Button><Button icon={Plus} variant="primary" onClick={() => setModal("local-run")}>{L(t,"Pull image","拉取镜像")}</Button></div><ImageTable t={t} setToast={() => {}} /></div>;
  return <div className="content-scroll"><section className="surface-panel"><SectionHeader title={t[section] ?? section} detail={L(t,"Current typed resource truth from Apple container CLI","来自 Apple container CLI 的当前类型化资源真值")} action={<Button icon={Plus} variant="primary">{L(t,"Create","创建")}</Button>} /><EmptyState icon={section === "networks" ? Network : section === "registries" ? Key : HardDrives} title={L(t,`No custom ${section}`,`没有自定义${t[section] ?? section}`)} detail={L(t,"Built-in or unavailable resources are not shown as user-created objects.","内置或不可用资源不会显示为用户创建的对象。")}/></section></div>;
}

function SnippetsView({ t, setModal }) {
  const rows = t.locale === "zh" ? [["检查服务状态", "systemctl status {{service}} --no-pager", "Low", "生产、预发布"], ["磁盘用量报告", "df -h {{path}}", "Low", "全部环境"], ["检查可用软件更新", "apt list --upgradable", "Medium", "开发、预发布"]] : [["Check service status", "systemctl status {{service}} --no-pager", "Low", "Production, Staging"], ["Disk usage report", "df -h {{path}}", "Low", "All environments"], ["Package updates available", "apt list --upgradable", "Medium", "Development, Staging"]];
  return <div className="standalone-page"><header className="standalone-header"><div><p className="eyebrow">{L(t,"Library","模板库")}</p><h1>{t.snippets}</h1><p>{L(t,"Reusable, typed, environment-bound one-shot commands.","可复用、类型化并绑定环境的一次性命令。")}</p></div><Button icon={Plus} variant="primary" onClick={() => setModal("snippet")}>{L(t,"New snippet","新建模板")}</Button></header><div className="page-toolbar"><div className="search-field"><MagnifyingGlass size={16} /><input placeholder={L(t,"Search snippets","搜索命令模板")} /></div><Button icon={Funnel}>{t.filter}</Button></div><div className="data-table-wrap surface-panel"><table className="data-table"><thead><tr><th>{L(t,"Name","名称")}</th><th>{L(t,"Template","模板")}</th><th>{L(t,"Risk","风险")}</th><th>{L(t,"Allowed environments","允许环境")}</th><th /></tr></thead><tbody>{rows.map((row) => <tr key={row[0]}><td><span className="resource-name"><Code size={16} />{row[0]}</span></td><td className="mono cell-muted">{row[1]}</td><td><StatusPill status={row[2] === "Low" ? "healthy" : "warning"}>{row[2] === "Low" ? L(t,"Low","低") : L(t,"Medium","中")}</StatusPill></td><td>{row[3]}</td><td><IconButton label={L(t,"More","更多")}><DotsThree size={18} /></IconButton></td></tr>)}</tbody></table></div></div>;
}

function AuditTable({ compact = false, local = false, t = copy.en }) {
  const rows = local ? [["20:01:42", "containerRun", "verified", "Container started and truth refreshed"], ["19:42:11", "imagePull", "verified", "Image digest confirmed"], ["18:04:08", "systemStart", "verified", "Service running after start"]] : [["20:03:12", "remoteCommand", "success", "Command completed"], ["20:02:54", "dockerRefresh", "success", "Docker snapshot refreshed"], ["19:51:20", "hostProbe", "success", "Host probe completed"], ["18:44:03", "terminalSession", "cancelled", "Terminal closed by user"], ["17:12:19", "knownHost", "success", "Host key matched"]];
  return <div className={`data-table-wrap ${compact ? "surface-panel" : ""}`}><table className="data-table"><thead><tr><th>{L(t,"Time","时间")}</th><th>{L(t,"Event","事件")}</th><th>{L(t,"Outcome","结果")}</th><th>{L(t,"Summary","摘要")}</th></tr></thead><tbody>{rows.map((row) => <tr key={row.join()}><td className="mono cell-muted">{row[0]}</td><td>{row[1]}</td><td><StatusPill status={row[2] === "success" || row[2] === "verified" ? "healthy" : "neutral"}>{row[2] === "success" ? L(t,"success","成功") : row[2] === "verified" ? L(t,"verified","已验证") : L(t,"cancelled","已取消")}</StatusPill></td><td>{L(t,row[3],({"Command completed":"命令执行完成","Docker snapshot refreshed":"Docker 快照已刷新","Host probe completed":"主机探测完成","Terminal closed by user":"用户关闭终端","Host key matched":"主机密钥匹配","Container started and truth refreshed":"容器已启动并刷新真值","Image digest confirmed":"镜像摘要已确认","Service running after start":"服务启动后运行正常"})[row[3]] ?? row[3])}</td></tr>)}</tbody></table></div>;
}

function GlobalAuditView({ t }) {
  return <div className="standalone-page"><header className="standalone-header"><div><p className="eyebrow">{L(t,"Local records","本地记录")}</p><h1>{t.audit}</h1><p>{L(t,"Redacted security and operational events. Raw commands, output, and secrets are excluded.","脱敏后的安全与操作事件；原始命令、输出和秘密均被排除。")}</p></div><Button icon={DownloadSimple}>{L(t,"Export filtered","导出筛选结果")}</Button></header><div className="page-toolbar"><div className="search-field"><MagnifyingGlass size={16} /><input placeholder={L(t,"Search summaries","搜索摘要")} /></div><Segmented ariaLabel={L(t,"Audit outcome","审计结果")} value="all" onChange={() => {}} options={[{ value: "all", label: L(t,"All outcomes","全部结果") }, { value: "success", label: L(t,"Success","成功") }, { value: "failure", label: L(t,"Failure","失败") }]} /><Button icon={SlidersHorizontal}>{t.filter}</Button></div><AuditTable t={t} /></div>;
}

function SettingsView({ t, theme, setTheme, lang, setLang, setToast, setModal }) {
  const [section, setSection] = useState("general");
  const [background, setBackground] = useState(true);
  const [lockOnSleep, setLockOnSleep] = useState(true);
  const [auditRetention, setAuditRetention] = useState(true);
  const [pasteSafety, setPasteSafety] = useState(true);
  const nav = [["general", GearSix, L(t,"General","通用")], ["security", ShieldCheck, L(t,"Security","安全")], ["data", Database, L(t,"Local data","本地数据")], ["terminal", TerminalWindow, t.terminal]];
  return <div className="settings-page"><header className="standalone-header"><div><p className="eyebrow">Capsule</p><h1>{t.settings}</h1><p>{L(t,"Appearance, language, security, and local data preferences.","管理外观、语言、安全与本地数据偏好。")}</p></div><Button variant="primary" icon={Check} onClick={() => setToast(L(t,"Settings saved","设置已保存"))}>{t.save}</Button></header><div className="settings-layout"><nav className="settings-nav">{nav.map(([id, Icon, label]) => <button key={id} className={section === id ? "is-active" : ""} onClick={() => setSection(id)}><Icon size={16} />{label}</button>)}</nav><main className="settings-content">
    {section === "general" ? <><section className="settings-section"><SectionHeader title={t.appearance} detail={L(t,"Choose a stable theme or follow the macOS appearance.","选择固定主题，或跟随 macOS 外观。")}/><Segmented ariaLabel={t.appearance} value={theme} onChange={setTheme} options={[{ value: "system", label: t.system, icon: Desktop }, { value: "light", label: t.light, icon: Sun }, { value: "dark", label: t.dark, icon: Moon }]} /><div className="theme-previews"><button className={theme === "light" ? "is-selected" : ""} onClick={() => setTheme("light")}><span className="preview-window preview-window--light"><i /><i /><i /></span><strong>{t.light}</strong></button><button className={theme === "dark" ? "is-selected" : ""} onClick={() => setTheme("dark")}><span className="preview-window preview-window--dark"><i /><i /><i /></span><strong>{t.dark}</strong></button></div></section><section className="settings-section"><SectionHeader title={t.language} detail={L(t,"UI language changes immediately. Dates, numbers, units, and pluralization follow this locale.","界面语言立即切换；日期、数字、单位与复数规则使用相同地区设置。")}/><div className="language-options"><button className={lang === "en" ? "is-selected" : ""} onClick={() => setLang("en")}><Globe size={18} /><span><strong>English</strong><small>English (United States)</small></span>{lang === "en" ? <Check size={17} weight="bold" /> : null}</button><button className={lang === "zh" ? "is-selected" : ""} onClick={() => setLang("zh")}><Globe size={18} /><span><strong>简体中文</strong><small>中文（简体）</small></span>{lang === "zh" ? <Check size={17} weight="bold" /> : null}</button></div></section><section className="settings-section"><SectionHeader title={L(t,"Background refresh","后台刷新")} detail={L(t,"Refresh only while Capsule is active and the encrypted Vault is unlocked.","仅在 Capsule 活跃且加密凭据库已解锁时刷新。")}/><Toggle checked={background} onChange={setBackground} label={L(t,"Refresh active Hosts every 5 minutes","每 5 分钟刷新活跃主机")} detail={L(t,"Stops immediately when the app becomes inactive or the Vault locks.","应用进入非活跃状态或凭据库锁定时立即停止。")}/></section></> : null}
    {section === "security" ? <><section className="settings-section"><SectionHeader title={L(t,"Credential Vault","凭据库")} detail={L(t,"Encrypted secrets are available only while this app session owns an unlocked Vault.","加密秘密仅在当前应用会话拥有已解锁凭据库时可用。")} action={<StatusPill status="healthy">{L(t,"Unlocked","已解锁")}</StatusPill>} /><dl className="fact-list"><div><dt>{L(t,"Credentials","凭据")}</dt><dd>4</dd></div><div><dt>{L(t,"Encryption","加密")}</dt><dd>XChaCha20-Poly1305</dd></div><div><dt>{L(t,"Last backup","上次备份")}</dt><dd>{L(t,"7 days ago","7 天前")}</dd></div></dl><Button icon={LockKey} variant="primary" onClick={() => setModal("vault")}>{L(t,"Manage Vault","管理凭据库")}</Button></section><section className="settings-section"><SectionHeader title={L(t,"Trust and session policy","信任与会话策略")} detail={L(t,"Unknown or changed host keys always stop the connection for review.","未知或发生变化的主机密钥始终会中止连接并要求检查。")}/><Toggle checked={lockOnSleep} onChange={setLockOnSleep} label={L(t,"Lock Vault when this Mac sleeps","Mac 进入睡眠时锁定凭据库")} detail={L(t,"Owned SSH and terminal work cancels and completes cleanup before locking.","锁定前取消由应用拥有的 SSH 与终端任务，并完成清理。")}/></section></> : null}
    {section === "data" ? <><section className="settings-section"><SectionHeader title={L(t,"Application data","应用数据")} detail={L(t,"Metadata, encrypted Vault data, audit events, and runtime preferences stay local.","元数据、加密凭据库、审计事件与运行时偏好均保留在本机。")} /><dl className="fact-list"><div><dt>{L(t,"Location","位置")}</dt><dd className="mono">~/Library/Application Support/Capsule</dd></div><div><dt>{L(t,"Schema","模型版本")}</dt><dd className="mono">v8</dd></div><div><dt>{L(t,"Permissions","权限")}</dt><dd className="mono">0700 / 0600</dd></div></dl><div className="settings-actions"><Button icon={DownloadSimple}>{L(t,"Export encrypted backup","导出加密备份")}</Button><Button icon={UploadSimple}>{L(t,"Restore backup","恢复备份")}</Button></div></section><section className="settings-section"><SectionHeader title={L(t,"Audit retention","审计保留")} detail={L(t,"Audit records never include raw commands, output, or secret payloads.","审计记录绝不包含原始命令、输出或秘密内容。")} /><Toggle checked={auditRetention} onChange={setAuditRetention} label={L(t,"Keep redacted audit events for 90 days","保留 90 天脱敏审计事件")} /></section></> : null}
    {section === "terminal" ? <><section className="settings-section"><SectionHeader title={L(t,"Terminal presentation","终端显示")} detail={L(t,"Terminal colors follow the selected app theme while ANSI colors preserve meaning.","终端颜色跟随应用主题，同时保留 ANSI 颜色语义。")} /><div className="form-grid form-grid--2"><Field label={L(t,"Font size","字号")}><select className="select"><option>13 px</option><option>14 px</option><option>15 px</option></select></Field><Field label={L(t,"Scrollback","回滚行数")}><select className="select"><option>10,000</option><option>25,000</option><option>50,000</option></select></Field></div></section><section className="settings-section"><SectionHeader title={L(t,"Input safety","输入安全")} detail={L(t,"Potentially multiline or control-character paste is always reviewed before sending.","可能包含多行或控制字符的粘贴内容，发送前始终需要检查。")} /><Toggle checked={pasteSafety} onChange={setPasteSafety} label={L(t,"Require paste review","粘贴前要求检查")} detail={L(t,"Single-line plain text can be sent without an extra step.","单行纯文本可直接发送，无需额外步骤。")}/></section></> : null}
  </main></div></div>;
}

function AddHostModal({ t, onClose, onSave }) {
  const [step, setStep] = useState(1);
  const [name, setName] = useState("");
  const [address, setAddress] = useState("");
  return <Modal title={t.addHost} subtitle={L(t,"Host metadata and encrypted credentials stay local to this Mac.","主机元数据与加密凭据仅保留在这台 Mac。") } onClose={onClose} size="large" footer={<><Button onClick={step === 1 ? onClose : () => setStep(1)}>{step === 1 ? t.cancel : L(t,"Back","返回")}</Button><Button variant="primary" onClick={step === 1 ? () => setStep(2) : onSave} disabled={step === 1 && (!name || !address)}>{step === 1 ? L(t,"Continue","继续") : L(t,"Save Host","保存主机")}</Button></>}><div className="stepper"><span className="is-current">1<em>{L(t,"Host","主机")}</em></span><i /><span className={step === 2 ? "is-current" : ""}>2<em>{L(t,"Credential","凭据")}</em></span></div>{step === 1 ? <div className="modal-form"><div className="form-grid form-grid--2"><Field label={L(t,"Display name","显示名称")} value={name} onChange={setName} placeholder="prod-web-02" /><Field label={L(t,"Environment","环境")}><select className="select"><option>{L(t,"Production","生产")}</option><option>{L(t,"Staging","预发布")}</option><option>{L(t,"Development","开发")}</option><option>{L(t,"Homelab","家庭实验室")}</option></select></Field></div><Field label={L(t,"Hostname or IP","主机名或 IP")} value={address} onChange={setAddress} placeholder="web-02.prod.example.com" mono /><div className="form-grid form-grid--3"><Field label={L(t,"Username","用户名")} value="ops" onChange={() => {}} mono /><Field label={L(t,"Port","端口")} value="22" onChange={() => {}} mono /><Field label={L(t,"Group","分组")} value={L(t,"Web Servers","Web 服务器")} onChange={() => {}} /></div><Field label={L(t,"Default remote path","默认远程路径")} value="/srv/www" onChange={() => {}} mono /></div> : <div className="modal-form"><Field label={L(t,"Authentication","认证方式")}><select className="select"><option>{L(t,"Private key","私钥")}</option><option>{L(t,"Password","密码")}</option><option>{L(t,"Private key + passphrase","私钥 + 口令")}</option></select></Field><Field label={L(t,"Credential name","凭据名称")} value={L(t,"Production deploy key","生产部署密钥")} onChange={() => {}} /><Field label={L(t,"Private key","私钥")} value="••••••••••••••••" onChange={() => {}} type="password" /><div className="notice notice--secure"><ShieldCheck size={18} /><span><strong>{L(t,"Encrypted before storage","存储前加密")}</strong><small>{L(t,"Secrets are stored only in the Capsule Encrypted Credential Vault.","秘密只会存储在 Capsule 加密凭据库中。")}</small></span></div></div>}</Modal>;
}

function CommandPreviewModal({ t, onClose, onRun }) {
  const [reviewed, setReviewed] = useState(false);
  return <Modal title={t.preview} subtitle={L(t,"This immutable request is exactly what Capsule will send.","这个不可变请求就是 Capsule 将要发送的确切内容。") } onClose={onClose} size="large" footer={<><Button onClick={onClose}>{t.cancel}</Button><Button variant="primary" icon={Play} disabled={!reviewed} onClick={onRun}>{t.confirm}</Button></>}><div className="review-summary"><div><span>{L(t,"Target Host","目标主机")}</span><strong>prod-web-01</strong><small className="mono">ops@web-01.prod.example.com:22</small></div><div><span>{L(t,"Environment","环境")}</span><StatusPill status="neutral">{L(t,"Production","生产")}</StatusPill></div><div><span>{L(t,"Risk","风险")}</span><StatusPill status="warning">{L(t,"Medium","中")}</StatusPill></div><div><span>{L(t,"Timeout","超时")}</span><strong>{L(t,"120 seconds","120 秒")}</strong></div></div><div className="code-review"><header><span>{L(t,"Executable request","可执行请求")}</span><Button icon={Copy}>{L(t,"Copy","复制")}</Button></header><pre>systemctl status nginx --no-pager</pre></div><div className="output-policy"><span><strong>stdout</strong><em>1 MiB</em></span><span><strong>stderr</strong><em>1 MiB</em></span><span><strong>{L(t,"combined","合计")}</strong><em>2 MiB</em></span></div><Toggle checked={reviewed} onChange={setReviewed} label={L(t,"I reviewed this Host, command, timeout, and output policy.","我已检查此主机、命令、超时和输出策略。")} detail={L(t,"Any change to the request requires a new review.","请求发生任何变化都必须重新检查。")}/></Modal>;
}

function DestructiveModal({ t, onClose, onConfirm }) {
  const [checked, setChecked] = useState(false);
  return <Modal title={L(t,"Review impact","检查影响")} subtitle={L(t,"Remote state was revalidated for this exact resource.","已针对这个确切资源重新验证远程状态。") } onClose={onClose} footer={<><Button onClick={onClose}>{t.cancel}</Button><Button variant="danger" icon={Warning} onClick={onConfirm} disabled={!checked}>{L(t,"Stop container","停止容器")}</Button></>}><div className="impact-header"><span className="impact-icon"><Warning size={23} weight="fill" /></span><div><h3>{L(t,"Stop nginx-proxy?","停止 nginx-proxy？")}</h3><p>{L(t,"Active connections may be interrupted until the container restarts.","容器重新启动前，活动连接可能会中断。")}</p></div></div><dl className="fact-list"><div><dt>{L(t,"Host","主机")}</dt><dd>prod-web-01 · {L(t,"Production","生产")}</dd></div><div><dt>{L(t,"Container","容器")}</dt><dd className="mono">nginx-proxy · e4d9…a2f1</dd></div><div><dt>{L(t,"Current state","当前状态")}</dt><dd>{L(t,"Running · healthy","运行中 · 健康")}</dd></div><div><dt>{L(t,"Dependencies","依赖")}</dt><dd>{L(t,"2 published ports · web-stack","2 个公开端口 · web-stack")}</dd></div><div><dt>{L(t,"Recovery","恢复方式")}</dt><dd>{L(t,"Start the same container from its current configuration.","使用当前配置重新启动同一容器。")}</dd></div></dl><Toggle checked={checked} onChange={setChecked} label={L(t,"I understand the interruption and confirmed the target.","我了解中断影响并已确认目标。")}/></Modal>;
}

function VaultModal({ t, onClose }) {
  return <Modal title={L(t,"Encrypted Credential Vault","加密凭据库")} subtitle={L(t,"Unlocked for this app session. The master password is never persisted.","当前应用会话已解锁；主密码绝不会持久化。") } onClose={onClose} footer={<Button variant="primary" onClick={onClose}>{t.close}</Button>}><div className="vault-hero"><span><LockKey size={28} weight="duotone" /></span><div><StatusPill status="healthy">{L(t,"Unlocked","已解锁")}</StatusPill><h3>{L(t,"4 credentials available","4 个凭据可用")}</h3><p>{L(t,"Secrets are decrypted only when an owned operation requires them.","仅在应用拥有的操作需要时解密秘密。")}</p></div></div><div className="vault-actions"><Button icon={UploadSimple}>{L(t,"Restore encrypted backup","恢复加密备份")}</Button><Button icon={DownloadSimple}>{L(t,"Export encrypted backup","导出加密备份")}</Button><Button icon={Key}>{L(t,"Change master password","修改主密码")}</Button></div><div className="danger-zone"><div><strong>{L(t,"Lock Vault now","立即锁定凭据库")}</strong><span>{L(t,"Active SSH work will cancel and wait for cleanup.","活动 SSH 任务会取消，并等待清理完成。")}</span></div><Button variant="danger">{L(t,"Lock now","立即锁定")}</Button></div></Modal>;
}

function OperationModal({ type, t, onClose, onSave }) {
  if (type === "host-more") return <Modal title={L(t,"Host actions","主机操作")} subtitle={L(t,"Choose a scoped action for prod-web-01.","为 prod-web-01 选择一个范围明确的操作。") } onClose={onClose}><div className="action-list"><button><GearSix size={18} /><span><strong>{L(t,"Edit Host","编辑主机")}</strong><small>{L(t,"Metadata, credential binding, and default path","元数据、凭据绑定与默认路径")}</small></span></button><button><ShieldCheck size={18} /><span><strong>{L(t,"Verify host key","验证主机密钥")}</strong><small>{L(t,"Compare the current ED25519 fingerprint","比较当前 ED25519 指纹")}</small></span></button><button className="is-danger"><Trash size={18} /><span><strong>{L(t,"Remove Host","移除主机")}</strong><small>{L(t,"Credentials remain in the Vault until removed separately","凭据仍保留在凭据库，需单独移除")}</small></span></button></div></Modal>;
  if (type === "handoff") return <Modal title={L(t,"Open in Terminal.app","在 Terminal.app 中打开")} subtitle={L(t,"Capsule will hand off a host alias, never a plaintext secret.","Capsule 只会交接主机别名，绝不会传递明文秘密。") } onClose={onClose} footer={<><Button onClick={onClose}>{t.cancel}</Button><Button icon={ArrowSquareOut} variant="primary" onClick={onSave}>{L(t,"Continue to Terminal.app","继续打开 Terminal.app")}</Button></>}><div className="notice notice--secure"><ShieldCheck size={18} /><span><strong>{L(t,"Safe handoff","安全交接")}</strong><small>{L(t,"Terminal.app receives the verified destination and uses the approved system handoff path.","Terminal.app 会收到已验证的目标，并使用获准的系统交接路径。")}</small></span></div></Modal>;
  if (type === "paste") return <Modal title={L(t,"Paste safety","粘贴保护")} subtitle={L(t,"Review multiline or control-character input before it reaches the PTY.","多行或包含控制字符的输入在到达 PTY 前必须检查。") } onClose={onClose} footer={<Button variant="primary" onClick={onClose}>{t.close}</Button>}><div className="code-review"><header><span>{L(t,"Input policy","输入策略")}</span></header><pre>{L(t,"Single-line plain text: send directly\nMultiline text: require review\nControl characters: block and explain","单行纯文本：直接发送\n多行文本：要求检查\n控制字符：阻止并说明原因")}</pre></div></Modal>;
  const isSnippet = type === "snippet";
  const isLocal = type === "local-run";
  return <Modal title={isSnippet ? L(t,"New command snippet","新建命令模板") : isLocal ? L(t,"Run local container","运行本地容器") : L(t,"Run container","运行容器")} subtitle={isSnippet ? L(t,"Create a typed template with an explicit environment and risk boundary.","创建具有明确环境与风险边界的类型化模板。") : L(t,"Review the image, resource limits, and target before creating the request.","创建请求前检查镜像、资源限制与目标。") } onClose={onClose} size="large" footer={<><Button onClick={onClose}>{t.cancel}</Button><Button variant="primary" icon={isSnippet ? Check : Play} onClick={onSave}>{isSnippet ? t.save : t.run}</Button></>}><div className="modal-form">{isSnippet ? <><Field label={L(t,"Name","名称")} value="" onChange={() => {}} placeholder={L(t,"Check service status","检查服务状态")} /><Field label={L(t,"Command template","命令模板")} value="systemctl status {{service}} --no-pager" onChange={() => {}} mono /><div className="form-grid form-grid--2"><Field label={L(t,"Risk","风险")}><select className="select"><option>{L(t,"Low","低")}</option><option>{L(t,"Medium","中")}</option></select></Field><Field label={L(t,"Allowed environments","允许环境")}><select className="select"><option>{L(t,"Production and Staging","生产与预发布")}</option><option>{L(t,"All environments","全部环境")}</option></select></Field></div><Field label={L(t,"Summary","摘要")} value="" onChange={() => {}} placeholder={L(t,"Describe the intended outcome","描述预期结果")} /></> : <><Field label={L(t,"Image reference","镜像引用")} value="nginx:1.27" onChange={() => {}} mono /><div className="form-grid form-grid--2"><Field label={L(t,"Container name","容器名称")} value={isLocal ? "local-nginx" : "nginx-canary"} onChange={() => {}} mono /><Field label={L(t,"Restart policy","重启策略")}><select className="select"><option>unless-stopped</option><option>no</option><option>on-failure</option></select></Field></div><div className="form-grid form-grid--3"><Field label={L(t,"CPU limit","CPU 上限")} value="2" onChange={() => {}} /><Field label={L(t,"Memory limit","内存上限")} value="1 GB" onChange={() => {}} /><Field label={L(t,"Published port","公开端口")} value="8080:80" onChange={() => {}} mono /></div><div className="notice"><Cube size={18} /><span><strong>{isLocal ? L(t,"Target: Local Runtime","目标：本地运行时") : L(t,"Target: prod-web-01","目标：prod-web-01")}</strong><small>{L(t,"The request is reviewed again before any mutation is sent.","发送任何变更前会再次检查请求。")}</small></span></div></>}</div></Modal>;
}

function App() {
  const [lang, setLang] = useState("en");
  const [theme, setTheme] = useState("dark");
  const [destination, setDestination] = useState("hosts");
  const [hostTab, setHostTab] = useState("overview");
  const [selectedHost, setSelectedHost] = useState(hosts[0].id);
  const [filter, setFilter] = useState("");
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false);
  const [railManuallyHidden, setRailManuallyHidden] = useState(false);
  const [modal, setModal] = useState(null);
  const [toast, setToast] = useState("");
  const t = copy[lang];
  const host = hosts.find((item) => item.id === selectedHost) ?? hosts[0];

  useEffect(() => {
    document.documentElement.lang = lang === "zh" ? "zh-Hans" : "en";
    document.documentElement.dataset.theme = theme;
    document.title = "Capsule — Precision Workbench";
  }, [lang, theme]);

  useEffect(() => {
    const handler = (event) => {
      if (event.key === "Escape") setModal(null);
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        document.querySelector(".host-rail .search-field input")?.focus();
      }
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  }, []);

  useEffect(() => {
    const narrowWindow = window.matchMedia("(max-width: 760px)");
    const hideRailAfterResize = () => {
      if (narrowWindow.matches) setRailManuallyHidden(true);
    };
    hideRailAfterResize();
    narrowWindow.addEventListener("change", hideRailAfterResize);
    return () => narrowWindow.removeEventListener("change", hideRailAfterResize);
  }, []);

  const hostRailVisible = destination === "hosts" && !railManuallyHidden;
  useEffect(() => {
    const closeRailOnEscape = (event) => {
      if (event.key === "Escape" && window.innerWidth <= 760 && hostRailVisible) setRailManuallyHidden(true);
    };
    window.addEventListener("keydown", closeRailOnEscape);
    return () => window.removeEventListener("keydown", closeRailOnEscape);
  }, [hostRailVisible]);
  const content = useMemo(() => {
    if (destination === "local") return <LocalRuntimeView t={t} setModal={setModal} />;
    if (destination === "snippets") return <SnippetsView t={t} setModal={setModal} />;
    if (destination === "audit") return <GlobalAuditView t={t} />;
    if (destination === "settings") return <SettingsView t={t} theme={theme} setTheme={setTheme} lang={lang} setLang={setLang} setToast={setToast} setModal={setModal} />;
    return <div className="host-detail"><HostHeader host={host} tab={hostTab} setTab={setHostTab} t={t} setModal={setModal} setToast={setToast} railHidden={!hostRailVisible} showRail={() => setRailManuallyHidden(false)} />{hostTab === "overview" ? <OverviewView host={host} t={t} /> : hostTab === "docker" ? <DockerView t={t} setModal={setModal} setToast={setToast} /> : hostTab === "commands" ? <CommandsView t={t} setModal={setModal} /> : hostTab === "terminal" ? <TerminalView t={t} setModal={setModal} /> : <HostAuditView t={t} />}</div>;
  }, [destination, host, hostTab, hostRailVisible, lang, t, theme]);

  const closeWithToast = (message) => { setModal(null); setToast(message); };

  return (
    <div className={`app-shell ${sidebarCollapsed ? "sidebar-collapsed" : ""} ${hostRailVisible ? "has-host-rail" : ""}`}>
      <AppSidebar active={destination} setActive={(id) => { setDestination(id); if (id === "hosts") setRailManuallyHidden(false); }} lang={lang} t={t} collapsed={sidebarCollapsed} setCollapsed={setSidebarCollapsed} openVault={() => setModal("vault")} inertState={Boolean(modal)} />
      {hostRailVisible ? <button className="drawer-scrim drawer-scrim--host" aria-label={t.close} onClick={() => setRailManuallyHidden(true)} /> : null}
      {destination === "hosts" ? <HostRail selected={selectedHost} setSelected={(id) => { setSelectedHost(id); setHostTab("overview"); if (window.innerWidth <= 760) setRailManuallyHidden(true); }} filter={filter} setFilter={setFilter} t={t} hidden={!hostRailVisible} onAdd={() => setModal("add-host")} onClose={() => setRailManuallyHidden(true)} /> : null}
      <main className="app-content" inert={Boolean(modal)}>{content}</main>
      {modal === "add-host" ? <AddHostModal t={t} onClose={() => setModal(null)} onSave={() => closeWithToast(L(t,"Host saved","主机已保存"))} /> : null}
      {modal === "command-preview" ? <CommandPreviewModal t={t} onClose={() => setModal(null)} onRun={() => closeWithToast(L(t,"Command dispatched · waiting for truth refresh","命令已发送 · 正在等待真值刷新"))} /> : null}
      {modal === "destructive" ? <DestructiveModal t={t} onClose={() => setModal(null)} onConfirm={() => closeWithToast(L(t,"Action completed · current truth refreshed","操作已完成 · 当前真值已刷新"))} /> : null}
      {modal === "vault" ? <VaultModal t={t} onClose={() => setModal(null)} /> : null}
      {["snippet", "docker-run", "local-run", "host-more", "handoff", "paste"].includes(modal) ? <OperationModal type={modal} t={t} onClose={() => setModal(null)} onSave={() => closeWithToast(L(t,"Action saved","操作已保存"))} /> : null}
      {toast ? <Toast message={toast} onClose={() => setToast("")} /> : null}
    </div>
  );
}

export { App };
