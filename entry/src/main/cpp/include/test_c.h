//
// Created on 2025/2/3.
//
// Node APIs are not fully supported. To solve the compilation error of the interface cannot be found,
// please include "napi/native_api.h".

#ifndef ANYIMAGINGREADER_TEST_C_H
#define ANYIMAGINGREADER_TEST_C_H

 
class test_c {
public:
    explicit test_c();
    ~test_c();
 
    int add(int a, int b);
    int sub(int a, int b);
};
 

#endif //ANYIMAGINGREADER_TEST_C_H
