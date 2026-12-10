{-# LANGUAGE TemplateHaskell #-}
module Main (main) where

import Language.Haskell.TH
import System.Posix.Process (getProcessID)

main :: IO ()
main = print ($(runIO (fmap toInteger getProcessID) >>= litE . integerL) :: Integer)
