import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../game/review.dart';
import 'common.dart';

/// Picks someone known to Ente, or names someone new.
class PersonPicker extends StatefulWidget {
  const PersonPicker({
    super.key,
    required this.backend,
    required this.people,
    required this.newNames,
  });

  final Backend backend;

  /// In the order to show them.
  final Future<List<PersonInfo>> people;

  /// Given to other faces in this review; choosing one again means them.
  final List<String> newNames;

  @override
  State<PersonPicker> createState() => _PersonPickerState();
}

class _PersonPickerState extends State<PersonPicker> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _name.text.trim();
    bool matches(String name) =>
        name.toLowerCase().contains(typed.toLowerCase());
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FutureBuilder(
          future: widget.people,
          builder: (context, snapshot) {
            final people = snapshot.data ?? const <PersonInfo>[];
            final known = {
              for (final person in people) person.name.toLowerCase(),
              for (final name in widget.newNames) name.toLowerCase(),
            };
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                if (snapshot.error case final error?)
                  Text(describeError(error)),
                Expanded(
                  child: ListView(
                    children: [
                      if (typed.isNotEmpty &&
                          !known.contains(typed.toLowerCase()))
                        _tile(
                          'New person: $typed',
                          const Icon(Icons.person_add_alt),
                          AssignNew(typed),
                        ),
                      for (final name in widget.newNames.where(matches))
                        _tile(
                          '$name (new)',
                          const Icon(Icons.person_add_alt),
                          AssignNew(name),
                        ),
                      for (final person in people)
                        if (matches(person.name))
                          _tile(
                            person.name,
                            ClipOval(
                              child: SizedBox.square(
                                dimension: 40,
                                child: FetchedImage(
                                  id: person.id,
                                  fetch: () =>
                                      widget.backend.personFace(person.id),
                                ),
                              ),
                            ),
                            AssignExisting(person.id, person.name),
                            count(person.photos.toInt(), 'picture'),
                          ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tile(
    String title,
    Widget leading,
    Decision decision, [
    String? subtitle,
  ]) => ListTile(
    leading: SizedBox.square(dimension: 40, child: Center(child: leading)),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    onTap: () => Navigator.pop(context, decision),
  );
}
