import 'package:flutter/material.dart';
import 'features/home/presentation/home_screen.dart';

class HDSApp extends StatelessWidget{
  const HDSApp({super.key});

  @override

  Widget build(BuildContext context){
    return MaterialApp(
      home: HomeScreen(),
    );
  }
}