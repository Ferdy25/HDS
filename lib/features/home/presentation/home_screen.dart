import 'package:flutter/material.dart';
import 'widgets/home_header.dart';
import 'widgets/weekly_date_selector.dart';
import 'widgets/today_habit_section.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DateTime selectedDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HomeHeader(),
              SizedBox(height: 24),
              WeeklyDateSelector(
              selectedDate: selectedDate,
              onDateSelected: (date) {
                setState(() {
                  selectedDate = date;
                });
              },
            ),
            SizedBox(height: 24),

            TodayHabitSection(
              selectedDate: selectedDate,
            ),
            ],
          ),
        ),
      ),
    );
  }
}