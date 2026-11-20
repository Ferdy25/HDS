import 'package:flutter/material.dart';

class HomeHeader extends StatelessWidget{
  const HomeHeader ({super.key});

  @override
  Widget build(BuildContext context){
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Hello, User!',
        style: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.bold,
        ),
      ),
      SizedBox(height: 8),
      Text('Ready to build your Good Habbit?',
      style: TextStyle(
      fontSize: 14,
      color: Colors.grey,
       ),
      ),
      ],
    );
  }
}