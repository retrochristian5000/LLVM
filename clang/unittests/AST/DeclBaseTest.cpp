//===- unittests/AST/DeclBaseTest.cpp --- Declaration tests----------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Unit tests for Decl class in the AST.
//
//===----------------------------------------------------------------------===//

#include "clang/AST/DeclBase.h"
#include "clang/AST/DeclContextInternals.h"
#include "clang/AST/ASTContext.h"
#include "clang/AST/DeclCXX.h"
#include "clang/AST/Type.h"
#include "clang/ASTMatchers/ASTMatchFinder.h"
#include "clang/ASTMatchers/ASTMatchers.h"
#include "clang/Basic/LLVM.h"
#include "clang/Tooling/Tooling.h"
#include "llvm/ADT/SmallVector.h"
#include "gtest/gtest.h"

using ::clang::BindingDecl;
using ::clang::ast_matchers::bindingDecl;
using ::clang::ast_matchers::hasName;
using ::clang::ast_matchers::match;
using ::clang::ast_matchers::selectFirst;

TEST(DeclGetFunctionType, BindingDecl) {
  llvm::StringRef Code = R"cpp(
    template <typename A, typename B>
    struct Pair {
      A AnA;
      B AB;
    };

    void target(int *i) {
      Pair<void (*)(int *), bool> P;
      auto [FunctionPointer, B] = P;
      FunctionPointer(i);
    }
  )cpp";

  auto AST =
      clang::tooling::buildASTFromCodeWithArgs(Code, /*Args=*/{"-std=c++20"});
  clang::ASTContext &Ctx = AST->getASTContext();

  auto *BD = selectFirst<clang::BindingDecl>(
      "FunctionPointer",
      match(bindingDecl(hasName("FunctionPointer")).bind("FunctionPointer"),
            Ctx));
  ASSERT_NE(BD, nullptr);

  EXPECT_NE(BD->getFunctionType(), nullptr);

  // Emulate a call before the BindingDecl has a bound type.
  const_cast<clang::BindingDecl *>(BD)->setBinding(clang::QualType(), nullptr);
  EXPECT_EQ(BD->getFunctionType(), nullptr);
}

TEST(StoredDeclsListTest, EraseAndAppendAcrossAllRepresentations) {
  auto AST = clang::tooling::buildASTFromCode(
      "void f(int); void f(char); void f(float); void f(double); "
      "void f(long);");
  ASSERT_TRUE(AST);
  clang::ASTContext &Ctx = AST->getASTContext();
  auto Lookup = Ctx.getTranslationUnitDecl()->lookup(&Ctx.Idents.get("f"));
  llvm::SmallVector<clang::NamedDecl *, 5> Decls(Lookup.begin(), Lookup.end());
  ASSERT_EQ(Decls.size(), 5u);
  auto Collect = [](const clang::StoredDeclsList &List) {
    auto Result = List.getLookupResult();
    return llvm::SmallVector<clang::NamedDecl *, 5>(Result.begin(), Result.end());
  };

  // Exercise every survivor subset in both removal orders, including an
  // empty list, singleton head, and a nonempty linked tail.
  for (bool Reverse : {false, true}) {
    for (unsigned Mask = 0; Mask != 16; ++Mask) {
      SCOPED_TRACE(::testing::Message() << "mask=" << Mask
                                       << " reverse=" << Reverse);
      clang::StoredDeclsList List;
      for (unsigned I = 0; I != 4; ++I)
        List.addOrReplaceDecl(Decls[I]);
      List.setHasExternalDecls();
      llvm::SmallVector<clang::NamedDecl *, 5> Expected;
      for (unsigned I = 0; I != 4; ++I) {
        if (Mask & (1u << I))
          Expected.push_back(Decls[I]);
        unsigned Index = Reverse ? 3 - I : I;
        if (!(Mask & (1u << Index)))
          List.remove(Decls[Index]);
      }
      EXPECT_EQ(Collect(List), Expected);
      EXPECT_TRUE(List.hasExternalDecls());

      List.replaceExternalDecls(llvm::ArrayRef<clang::NamedDecl *>(Decls[4]));
      Expected.push_back(Decls[4]);
      EXPECT_EQ(Collect(List), Expected);
      EXPECT_FALSE(List.hasExternalDecls());
    }
  }

  // Replace several declarations in one erase_if pass, including a removed
  // final declaration after zero, one, or multiple retained nodes.
  for (unsigned Mask = 0; Mask != 16; ++Mask) {
    SCOPED_TRACE(Mask);
    clang::StoredDeclsList List;
    llvm::SmallVector<clang::NamedDecl *, 5> Expected, Replacements;
    for (unsigned I = 0; I != 4; ++I) {
      List.addOrReplaceDecl(Decls[I]);
      if (Mask & (1u << I))
        Expected.push_back(Decls[I]);
      else
        Replacements.push_back(Decls[I]);
    }
    List.setHasExternalDecls();
    Replacements.push_back(Decls[4]);
    List.replaceExternalDecls(Replacements);
    Expected.append(Replacements.begin(), Replacements.end());
    EXPECT_EQ(Collect(List), Expected);
    EXPECT_FALSE(List.hasExternalDecls());
  }
}
