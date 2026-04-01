import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../db/DBResult.dart';

// ── Palette ───────────────────────────────────────────────────────────────
const _bg      = Color(0xFF0F1117);
const _surface = Color(0xFF1A1D27);
const _border  = Color(0x12FFFFFF);
const _blue    = Color(0xFF1A73E8);
const _green   = Color(0xFF34A853);
const _amber   = Color(0xFFFBBC05);
const _red     = Color(0xFFEA4335);
const _purple  = Color(0xFF9C27B0);
const _textHi  = Colors.white;
const _textLo  = Color(0x99FFFFFF);

// Role colour by name ─────────────────────────────────────────────────────
Color _roleColor(String roleName) {
  final n = roleName.toLowerCase();
  if (n.contains('super'))   return _red;
  if (n.contains('admin'))   return const Color(0xFFEA4335);
  if (n.contains('manager')) return _amber;
  if (n.contains('cashier')) return _green;
  return _blue;
}

String _initials(String name) {
  final parts = name.trim().split(' ');
  if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  return name.isNotEmpty ? name[0].toUpperCase() : 'U';
}

// ─────────────────────────────────────────────────────────────────────────────
class UserManagementScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const UserManagementScreen({super.key, this.currentUser});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  bool   _loading = true;
  String? _error;

  List<Map<String, dynamic>> _users   = [];
  List<Map<String, dynamic>> _roles   = [];
  List<Map<String, dynamic>> _modules = [];
  List<Map<String, dynamic>> _stores = [];

  String _searchQuery = '';
  String _roleFilter  = 'all'; // 'all' or role_name

  bool get _isWindows {
    try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; }
  }

  int get _currentUserId => (widget.currentUser?['user_id'] as int?) ?? 0;

  @override
  void initState() { super.initState(); _loadUsers(); }

  Future<void> _loadUsers() async {
    setState(() { _loading = true; _error = null; });
    final result = await DBService.instance.fetchUsers();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _users   = _toList(result.data?['users']);
        _roles   = _toList(result.data?['roles']);
        _modules = _toList(result.data?['modules']);
        _stores = _toList(result.data?['stores']);

      } else {
        _error = result.message;
      }
    });
  }

  List<Map<String, dynamic>> _toList(dynamic v) =>
      (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

  // ── Filtered list ─────────────────────────────────────────────────────────
  List<Map<String, dynamic>> get _filtered => _users.where((u) {
    final rn          = (u['role_name'] as String? ?? '').toLowerCase();
    final matchRole   = _roleFilter == 'all' || rn == _roleFilter.toLowerCase();
    final q           = _searchQuery.toLowerCase();
    final matchSearch = q.isEmpty ||
        (u['full_name'] as String? ?? '').toLowerCase().contains(q) ||
        (u['username']  as String? ?? '').toLowerCase().contains(q) ||
        (u['email']     as String? ?? '').toLowerCase().contains(q);
    return matchRole && matchSearch;
  }).toList();

  // ── Toggle active ─────────────────────────────────────────────────────────
  Future<void> _toggleActive(Map<String, dynamic> user) async {
    final id       = user['user_id'] as int;
    final newState = !(user['is_active'] as bool? ?? true);
    setState(() => user['is_active'] = newState);
    final result = await DBService.instance.toggleUserActive(
        userId: id, isActive: newState, performedBy: _currentUserId);
    if (!mounted) return;
    if (!result.success) {
      setState(() => user['is_active'] = !newState);
      _snack(result.message, error: true);
    } else {
      _snack(newState ? 'User activated' : 'User deactivated');
    }
  }

  // ── Delete ────────────────────────────────────────────────────────────────
  Future<void> _confirmDelete(Map<String, dynamic> user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title: 'Delete User',
        message: 'Remove "${user['full_name']}" permanently? This cannot be undone.',
        confirmLabel: 'Delete', confirmColor: _red,
      ),
    );
    if (ok != true || !mounted) return;
    final result = await DBService.instance.deleteUser(
        userId: user['user_id'] as int, performedBy: _currentUserId);
    if (!mounted) return;
    if (result.success) {
      setState(() => _users.removeWhere((u) => u['user_id'] == user['user_id']));
      _snack('User deleted');
    } else {
      _snack(result.message, error: true);
    }
  }

  // ── Create / Edit ─────────────────────────────────────────────────────────
  Future<void> _openForm({Map<String, dynamic>? existing}) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UserFormDialog(
        existing: existing,
        roles: _roles,
        modules: _modules,
        stores: _stores,
        currentUserId: _currentUserId,
      ),
    );
    if (ok == true) _loadUsers();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _red : _green,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _blue));
    if (_error   != null) return _ErrorView(message: _error!, onRetry: _loadUsers);

    return Scaffold(
      backgroundColor: _bg,
      body: RefreshIndicator(
        color: _blue, backgroundColor: _surface, onRefresh: _loadUsers,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildHeader()),
            SliverToBoxAdapter(child: _buildFilters()),
            SliverToBoxAdapter(child: _buildStats()),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            _isWindows ? _buildTable() : _buildCards(),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
    child: Row(children: [
      const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('User Management',
            style: TextStyle(color: _textHi, fontSize: 24, fontWeight: FontWeight.w700)),
        SizedBox(height: 2),
        Text('Create, assign roles & manage accounts',
            style: TextStyle(color: _textLo, fontSize: 12)),
      ]),
      const Spacer(),
      IconButton(tooltip: 'Refresh',
          icon: const Icon(Icons.refresh_rounded, color: _textLo), onPressed: _loadUsers),
      const SizedBox(width: 8),
      FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: _blue,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_rounded, size: 18),
        label: const Text('New User'),
      ),
    ]),
  );

  Widget _buildFilters() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: _isWindows
        ? Row(children: [
      Expanded(child: _SearchBar(onChanged: (v) => setState(() => _searchQuery = v))),
      const SizedBox(width: 12),
      _RoleChips(roles: _roles, selected: _roleFilter,
          onChanged: (r) => setState(() => _roleFilter = r)),
    ])
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _SearchBar(onChanged: (v) => setState(() => _searchQuery = v)),
      const SizedBox(height: 10),
      _RoleChips(roles: _roles, selected: _roleFilter,
          onChanged: (r) => setState(() => _roleFilter = r)),
    ]),
  );

  Widget _buildStats() {
    final total    = _users.length;
    final active   = _users.where((u) => u['is_active'] == true).length;
    final byRole   = <String, int>{};
    for (final u in _users) {
      final rn = u['role_name'] as String? ?? 'Unknown';
      byRole[rn] = (byRole[rn] ?? 0) + 1;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        _MiniStat(label: 'Total',  value: '$total',  color: _blue),
        _MiniStat(label: 'Active', value: '$active', color: _green),
        ...byRole.entries.map((e) =>
            _MiniStat(label: e.key, value: '${e.value}', color: _roleColor(e.key))),
      ]),
    );
  }

  // ── Desktop table ─────────────────────────────────────────────────────────
  Widget _buildTable() => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Container(
        decoration: BoxDecoration(color: _surface,
            borderRadius: BorderRadius.circular(14), border: Border.all(color: _border)),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _border))),
            child: const Row(children: [
              Expanded(flex: 3, child: _TH('User')),
              Expanded(flex: 2, child: _TH('Email')),
              Expanded(flex: 2, child: _TH('Role')),
              Expanded(flex: 2, child: _TH('Permissions')),
              Expanded(flex: 1, child: _TH('Status')),
              SizedBox(width: 90, child: _TH('Actions')),
            ]),
          ),
          if (_filtered.isEmpty)
            const Padding(padding: EdgeInsets.all(32),
                child: Text('No users match your filter', style: TextStyle(color: _textLo)))
          else
            ..._filtered.asMap().entries.map((e) => _TableRow(
              user: e.value, isLast: e.key == _filtered.length - 1,
              onEdit:   () => _openForm(existing: e.value),
              onToggle: () => _toggleActive(e.value),
              onDelete: () => _confirmDelete(e.value),
            )),
        ]),
      ),
    ),
  );

  // ── Mobile cards ──────────────────────────────────────────────────────────
  Widget _buildCards() {
    if (_filtered.isEmpty) {
      return const SliverToBoxAdapter(child: Center(child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No users match your filter', style: TextStyle(color: _textLo)))));
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      sliver: SliverList(delegate: SliverChildBuilderDelegate(
            (_, i) => _UserCard(
          user: _filtered[i],
          onEdit:   () => _openForm(existing: _filtered[i]),
          onToggle: () => _toggleActive(_filtered[i]),
          onDelete: () => _confirmDelete(_filtered[i]),
        ),
        childCount: _filtered.length,
      )),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Desktop table row
// ─────────────────────────────────────────────────────────────────────────────
class _TableRow extends StatelessWidget {
  final Map<String, dynamic> user;
  final bool isLast;
  final VoidCallback onEdit, onToggle, onDelete;
  const _TableRow({required this.user, required this.isLast,
    required this.onEdit, required this.onToggle, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final isActive  = user['is_active']  as bool?   ?? true;
    final roleName  = user['role_name']  as String? ?? '';
    final name      = user['full_name']  as String? ?? '';
    final username  = user['username']   as String? ?? '';
    final email     = user['email']      as String? ?? '';
    final perms     = (user['permissions'] as List? ?? [])
        .cast<Map>().where((p) => p['can_access'] == true).length;
    final totalMods = (user['permissions'] as List? ?? []).length;

    return Container(
      decoration: BoxDecoration(
          border: isLast ? null : const Border(bottom: BorderSide(color: _border))),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(children: [
        Expanded(flex: 3, child: Row(children: [
          _Avatar(initials: _initials(name), color: _roleColor(roleName)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(color: _textHi, fontSize: 13, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis),
            Text('@$username', style: const TextStyle(color: _textLo, fontSize: 11)),
          ])),
        ])),
        Expanded(flex: 2, child: Text(email,
            style: const TextStyle(color: _textLo, fontSize: 12), overflow: TextOverflow.ellipsis)),
        Expanded(flex: 2, child: _RoleBadge(roleName: roleName)),
        Expanded(flex: 2, child: _PermBadge(granted: perms, total: totalMods)),
        Expanded(flex: 1, child: Switch(
            value: isActive, activeColor: _green, onChanged: (_) => onToggle())),
        SizedBox(width: 90, child: Row(children: [
          _IconBtn(icon: Icons.edit_rounded,          color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_outline_rounded, color: _red,  tooltip: 'Delete', onTap: onDelete),
        ])),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Mobile card
// ─────────────────────────────────────────────────────────────────────────────
class _UserCard extends StatelessWidget {
  final Map<String, dynamic> user;
  final VoidCallback onEdit, onToggle, onDelete;
  const _UserCard({required this.user, required this.onEdit,
    required this.onToggle, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final isActive = user['is_active'] as bool?   ?? true;
    final roleName = user['role_name'] as String? ?? '';
    final name     = user['full_name'] as String? ?? '';
    final username = user['username']  as String? ?? '';
    final email    = user['email']     as String? ?? '';
    final perms    = (user['permissions'] as List? ?? [])
        .cast<Map>().where((p) => p['can_access'] == true).length;
    final total    = (user['permissions'] as List? ?? []).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border)),
      child: Column(children: [
        Row(children: [
          _Avatar(initials: _initials(name), color: _roleColor(roleName)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(color: _textHi, fontSize: 14, fontWeight: FontWeight.w600)),
            Text('@$username', style: const TextStyle(color: _textLo, fontSize: 12)),
            if (email.isNotEmpty)
              Text(email, style: const TextStyle(color: _textLo, fontSize: 11)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _RoleBadge(roleName: roleName),
            const SizedBox(height: 6),
            _PermBadge(granted: perms, total: total),
          ]),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.circle, size: 8, color: isActive ? _green : _red),
          const SizedBox(width: 6),
          Text(isActive ? 'Active' : 'Inactive',
              style: TextStyle(color: isActive ? _green : _red,
                  fontSize: 12, fontWeight: FontWeight.w600)),
          const Spacer(),
          Switch(value: isActive, activeColor: _green, onChanged: (_) => onToggle()),
          _IconBtn(icon: Icons.edit_rounded,           color: _blue, tooltip: 'Edit',   onTap: onEdit),
          _IconBtn(icon: Icons.delete_outline_rounded,  color: _red,  tooltip: 'Delete', onTap: onDelete),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Create / Edit Dialog
// ─────────────────────────────────────────────────────────────────────────────
class _UserFormDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> roles;
  final List<Map<String, dynamic>> modules;
  final List<Map<String, dynamic>> stores;
  final int currentUserId;
  const _UserFormDialog({this.existing, required this.roles,
    required this.modules, required this.stores, required this.currentUserId});

  @override
  State<_UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<_UserFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _username, _password, _fullName, _email;

  int?   _selectedRoleId;
  // moduleId → can_access
  Map<int, bool> _perms = {};
  bool   _saving      = false;
  String? _errorMsg;
  bool   _obscurePass = true;
  int? _selectedStoreId;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _username = TextEditingController(text: e?['username'] ?? '');
    _password = TextEditingController();
    _fullName = TextEditingController(text: e?['full_name'] ?? '');
    _email    = TextEditingController(text: e?['email']    ?? '');
    _selectedRoleId = e?['role_id'] as int?;
    _selectedStoreId = e?['store_id'] as int?;


    // Pre-fill permissions from existing user
    if (e != null) {
      final rawPerms = e['permissions'] as List? ?? [];
      for (final p in rawPerms) {
        final map = Map<String, dynamic>.from(p as Map);
        _perms[map['module_id'] as int] = map['can_access'] as bool? ?? false;
      }
    } else {
      // Default: all false
      for (final m in widget.modules) {
        _perms[m['module_id'] as int] = false;
      }
    }
  }

  @override
  void dispose() {
    _username.dispose(); _password.dispose();
    _fullName.dispose(); _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedRoleId == null) {
      setState(() => _errorMsg = 'Please select a role');
      return;
    }
    setState(() { _saving = true; _errorMsg = null; });

    final permsList = _perms.entries
        .map((e) => {'module_id': e.key, 'can_access': e.value})
        .toList();

    DBResult result;
    if (_isEdit) {
      result = await DBService.instance.updateUser(
        userId:      widget.existing!['user_id'] as int,
        fullName:    _fullName.text.trim(),
        email:       _email.text.trim(),
        roleId:      _selectedRoleId,
        storeId: _selectedStoreId,
        permissions: permsList,
        performedBy: widget.currentUserId,
      );
    } else {
      result = await DBService.instance.createUser(
        username:    _username.text.trim(),
        password:    _password.text,
        fullName:    _fullName.text.trim(),
        email:       _email.text.trim(),
        storeId: _selectedStoreId,
        roleId:      _selectedRoleId!,
        permissions: permsList,
        performedBy: widget.currentUserId,
      );
    }

    if (!mounted) return;
    setState(() => _saving = false);
    if (result.success) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _errorMsg = result.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sw = MediaQuery.of(context).size.width;
    final dw = sw > 700 ? 580.0 : sw * 0.95;

    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dw,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Form(
            key: _formKey,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Header
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: _blue.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _blue.withOpacity(0.3))),
                  child: Icon(_isEdit ? Icons.edit_rounded : Icons.person_add_rounded,
                      color: _blue, size: 18),
                ),
                const SizedBox(width: 12),
                Text(_isEdit ? 'Edit User' : 'Create User',
                    style: const TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(icon: const Icon(Icons.close_rounded, color: _textLo, size: 20),
                    onPressed: () => Navigator.of(context).pop(false)),
              ]),
              const SizedBox(height: 24),

              // Full name + email
              sw > 700
                  ? Row(children: [
                Expanded(child: _field(_fullName, 'Full Name', Icons.badge_rounded,
                    validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null)),
                const SizedBox(width: 12),
                Expanded(child: _field(_email, 'Email', Icons.email_outlined)),
              ])
                  : Column(children: [
                _field(_fullName, 'Full Name', Icons.badge_rounded,
                    validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null),
                const SizedBox(height: 12),
                _field(_email, 'Email', Icons.email_outlined),
              ]),
              const SizedBox(height: 12),

              // Username + password (create only)
              if (!_isEdit) ...[
                sw > 700
                    ? Row(children: [
                  Expanded(child: _field(_username, 'Username', Icons.person_outline_rounded,
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null)),
                  const SizedBox(width: 12),
                  Expanded(child: _field(_password, 'Password', Icons.lock_outline_rounded,
                      obscure: true,
                      validator: (v) => (v?.isEmpty ?? true) ? 'Required' : null)),
                ])
                    : Column(children: [
                  _field(_username, 'Username', Icons.person_outline_rounded,
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null),
                  const SizedBox(height: 12),
                  _field(_password, 'Password', Icons.lock_outline_rounded,
                      obscure: true,
                      validator: (v) => (v?.isEmpty ?? true) ? 'Required' : null),
                ]),
                const SizedBox(height: 12),
              ],

              // Role selector — real roles from DB
              const _Label('Role'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8, runSpacing: 8,
                children: widget.roles.map((r) {
                  final id       = r['role_id']   as int;
                  final name     = r['role_name'] as String? ?? '';
                  final selected = _selectedRoleId == id;
                  final color    = _roleColor(name);
                  return ChoiceChip(
                    label: Text(name),
                    selected: selected,
                    selectedColor: color.withOpacity(0.2),
                    labelStyle: TextStyle(
                        color: selected ? color : _textLo,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                        fontSize: 13),
                    backgroundColor: _bg,
                    side: BorderSide(color: selected ? color.withOpacity(0.5) : _border),
                    onSelected: (_) => setState(() => _selectedRoleId = id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),

              // ADD after the role Wrap and its SizedBox:
              const SizedBox(height: 20),
              const _Label('Assigned Store'),
              const SizedBox(height: 8),
              if (widget.stores.isEmpty)
                const Text('No stores available',
                    style: TextStyle(color: _textLo, fontSize: 12))
              else
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: [
                    // None option
                    ChoiceChip(
                      label: const Text('None'),
                      selected: _selectedStoreId == null,
                      selectedColor: _blue.withOpacity(0.2),
                      labelStyle: TextStyle(
                          color: _selectedStoreId == null ? _blue : _textLo,
                          fontWeight: _selectedStoreId == null ? FontWeight.w600 : FontWeight.normal,
                          fontSize: 13),
                      backgroundColor: _bg,
                      side: BorderSide(
                          color: _selectedStoreId == null ? _blue.withOpacity(0.5) : _border),
                      onSelected: (_) => setState(() => _selectedStoreId = null),
                    ),
                    ...widget.stores.map((s) {
                      final id       = s['store_id']   as int;
                      final name     = s['store_name'] as String? ?? '';
                      final address  = s['address']    as String? ?? '';
                      final selected = _selectedStoreId == id;
                      return ChoiceChip(
                        label: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(name, style: TextStyle(
                                color: selected ? _green : _textHi,
                                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                                fontSize: 13)),
                            if (address.isNotEmpty)
                              Text(address, style: const TextStyle(
                                  color: _textLo, fontSize: 10)),
                          ],
                        ),
                        selected: selected,
                        selectedColor: _green.withOpacity(0.15),
                        backgroundColor: _bg,
                        side: BorderSide(
                            color: selected ? _green.withOpacity(0.5) : _border),
                        onSelected: (_) => setState(() => _selectedStoreId = id),
                      );
                    }),
                  ],
                ),
              // Module permissions — real modules from DB
              const _Label('Module Permissions'),
              const SizedBox(height: 4),
              const Text('Tap to toggle access per module',
                  style: TextStyle(color: _textLo, fontSize: 11)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8, runSpacing: 8,
                children: widget.modules.map((m) {
                  final mid  = m['module_id']   as int;
                  final name = m['module_name'] as String? ?? '';
                  final on   = _perms[mid] ?? false;
                  return GestureDetector(
                    onTap: () => setState(() => _perms[mid] = !on),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: on ? _blue.withOpacity(0.12) : _bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: on ? _blue.withOpacity(0.5) : _border),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            size: 13, color: on ? _blue : _textLo),
                        const SizedBox(width: 5),
                        Text(name, style: TextStyle(
                            color: on ? _blue : _textLo, fontSize: 12,
                            fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
                      ]),
                    ),
                  );
                }).toList(),
              ),

              // Error
              if (_errorMsg != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: _red.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _red.withOpacity(0.3))),
                  child: Row(children: [
                    const Icon(Icons.error_outline, color: _red, size: 15),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_errorMsg!,
                        style: const TextStyle(color: _red, fontSize: 12))),
                  ]),
                ),
              ],

              const SizedBox(height: 24),

              // Action buttons
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel', style: TextStyle(color: _textLo))),
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _blue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(_isEdit ? 'Save Changes' : 'Create User'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label, IconData icon,
      {bool obscure = false, String? Function(String?)? validator}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Label(label),
        const SizedBox(height: 6),
        TextFormField(
          controller: ctrl,
          obscureText: obscure && _obscurePass,
          validator: validator,
          style: const TextStyle(color: _textHi, fontSize: 14),
          decoration: InputDecoration(
            prefixIcon: Icon(icon, color: Colors.white38, size: 18),
            suffixIcon: obscure
                ? IconButton(
                icon: Icon(_obscurePass
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                    color: Colors.white30, size: 18),
                onPressed: () => setState(() => _obscurePass = !_obscurePass))
                : null,
            filled: true, fillColor: _bg,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _border)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _border)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _blue, width: 1.5)),
            errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _red)),
            errorStyle: const TextStyle(color: _red, fontSize: 11),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          ),
        ),
      ]);
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable small widgets
// ─────────────────────────────────────────────────────────────────────────────
class _Avatar extends StatelessWidget {
  final String initials; final Color color;
  const _Avatar({required this.initials, required this.color});
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 18, backgroundColor: color.withOpacity(0.15),
    child: Text(initials, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
  );
}

class _RoleBadge extends StatelessWidget {
  final String roleName;
  const _RoleBadge({required this.roleName});
  @override
  Widget build(BuildContext context) {
    final color = _roleColor(roleName);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withOpacity(0.35))),
      child: Text(roleName, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

class _PermBadge extends StatelessWidget {
  final int granted, total;
  const _PermBadge({required this.granted, required this.total});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: _purple.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6), border: Border.all(color: _purple.withOpacity(0.3))),
    child: Text('$granted / $total modules',
        style: const TextStyle(color: _purple, fontSize: 11, fontWeight: FontWeight.w500)),
  );
}

class _MiniStat extends StatelessWidget {
  final String label, value; final Color color;
  const _MiniStat({required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text(value, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: _textLo, fontSize: 12)),
    ]),
  );
}

class _SearchBar extends StatelessWidget {
  final ValueChanged<String> onChanged;
  const _SearchBar({required this.onChanged});
  @override
  Widget build(BuildContext context) => TextField(
    style: const TextStyle(color: _textHi, fontSize: 14),
    decoration: InputDecoration(
      hintText: 'Search name, username or email…',
      hintStyle: const TextStyle(color: _textLo, fontSize: 13),
      prefixIcon: const Icon(Icons.search_rounded, color: _textLo, size: 20),
      filled: true, fillColor: _surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _blue, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    onChanged: onChanged,
  );
}

class _RoleChips extends StatelessWidget {
  final List<Map<String, dynamic>> roles;
  final String selected;
  final ValueChanged<String> onChanged;
  const _RoleChips({required this.roles, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
    FilterChip(
      label: const Text('All'),
      selected: selected == 'all',
      selectedColor: _blue.withOpacity(0.2),
      labelStyle: TextStyle(
          color: selected == 'all' ? _blue : _textLo, fontSize: 12,
          fontWeight: selected == 'all' ? FontWeight.w600 : FontWeight.normal),
      backgroundColor: _surface,
      side: BorderSide(color: selected == 'all' ? _blue.withOpacity(0.5) : _border),
      onSelected: (_) => onChanged('all'),
    ),
    ...roles.map((r) {
      final name = (r['role_name'] as String? ?? '').toLowerCase();
      final sel  = selected.toLowerCase() == name;
      final col  = _roleColor(r['role_name'] as String? ?? '');
      return FilterChip(
        label: Text(r['role_name'] as String? ?? ''),
        selected: sel,
        selectedColor: col.withOpacity(0.2),
        labelStyle: TextStyle(
            color: sel ? col : _textLo, fontSize: 12,
            fontWeight: sel ? FontWeight.w600 : FontWeight.normal),
        backgroundColor: _surface,
        side: BorderSide(color: sel ? col.withOpacity(0.5) : _border),
        onSelected: (_) => onChanged(name),
      );
    }),
  ]);
}

class _TH extends StatelessWidget {
  final String text;
  const _TH(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: _textLo, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5));
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500));
}

class _IconBtn extends StatelessWidget {
  final IconData icon; final Color color; final String tooltip; final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.color, required this.tooltip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.all(6),
            child: Icon(icon, color: color, size: 18))),
  );
}

class _ConfirmDialog extends StatelessWidget {
  final String title, message, confirmLabel; final Color confirmColor;
  const _ConfirmDialog({required this.title, required this.message,
    required this.confirmLabel, required this.confirmColor});
  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: _surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    title: Text(title, style: const TextStyle(color: _textHi, fontWeight: FontWeight.w700)),
    content: Text(message, style: const TextStyle(color: _textLo, fontSize: 13)),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', style: TextStyle(color: _textLo))),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: confirmColor,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(confirmLabel),
      ),
    ],
  );
}

class _ErrorView extends StatelessWidget {
  final String message; final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off_rounded, color: _textLo, size: 48),
      const SizedBox(height: 16),
      Text(message, style: const TextStyle(color: _textLo, fontSize: 13), textAlign: TextAlign.center),
      const SizedBox(height: 20),
      ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: _blue),
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 16),
        label: const Text('Retry'),
      ),
    ]),
  ));
}