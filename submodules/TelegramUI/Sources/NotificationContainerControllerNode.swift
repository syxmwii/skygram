import Foundation
import SGSimpleSettings
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ChatMessageNotificationItem

private final class NotificationContainerControllerNodeView: UITracingLayerView {
    var hitTestImpl: ((CGPoint, UIEvent?) -> UIView?)?
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        return self.hitTestImpl?(point, event)
    }
}

final class NotificationContainerControllerNode: ASDisplayNode {
    private var validLayout: ContainerViewLayout?
    private var topItemAndNode: (NotificationItem, NotificationItemContainerNode)?
    private var blockingItemAndNode: (NotificationItem, NotificationItemContainerNode)?
    
    var displayingItemsUpdated: ((Bool) -> Void)?
    
    private var timeoutTimer: SwiftSignalKit.Timer?
    
    private var presentationData: PresentationData
    
    init(presentationData: PresentationData) {
        self.presentationData = presentationData
        
        super.init()
        
        self.setViewBlock({
            return NotificationContainerControllerNodeView()
        })
        
        self.backgroundColor = nil
        self.isOpaque = false
    }
    
    func updatePresentationData(_ presentationData: PresentationData) {
        self.presentationData = presentationData
    }
    
    override func didLoad() {
        super.didLoad()
        
        (self.view as! NotificationContainerControllerNodeView).hitTestImpl = { [weak self] point, event in
            return self?.hitTest(point, with: event)
        }
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.alpha == 0.0 {
            return nil
        }
        if let (_, blockingItemNode) = self.blockingItemAndNode {
            return blockingItemNode.hitTest(point, with: event)
        }
        if let (_, topItemNode) = self.topItemAndNode {
            return topItemNode.hitTest(point, with: event)
        }
        return nil
    }
    
    func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        self.validLayout = layout
        
        if let (_, topItemNode) = self.topItemAndNode {
            transition.updateFrame(node: topItemNode, frame: CGRect(origin: CGPoint(), size: layout.size))
            topItemNode.updateLayout(layout: layout, transition: transition)
        }
    }
    
    func removeItemsWithGroupingKey(_ key: AnyHashable) {
        if let (item, topItemNode) = self.topItemAndNode {
            if item.groupingKey == key {
                self.topItemAndNode = nil
                self.displayingItemsUpdated?(false)
                topItemNode.animateOut(completion: { [weak topItemNode] in
                    topItemNode?.removeFromSupernode()
                })
            }
        }
    }
    
    func clearPrivateBanner() {
        // An outgoing notification may still be animating behind its replacement.
        for case let node as NotificationItemContainerNode in self.subnodes ?? [] where node !== blockingItemAndNode?.1 {
            node.removeFromSupernode()
        }
        guard topItemAndNode != nil else { return }
        timeoutTimer?.invalidate()
        timeoutTimer = nil
        topItemAndNode = nil
        if blockingItemAndNode == nil { displayingItemsUpdated?(false) }
    }

    func previewIsland() {
        guard blockingItemAndNode == nil, topItemAndNode == nil || topItemAndNode?.0 is SkygramPreviewNotification else { return }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        enqueue(SkygramPreviewNotification(title: "NortGram", subtitle: ru ? "Так выглядит уведомление из острова" : "This is a Dynamic Island notification", color: presentationData.theme.list.itemPrimaryTextColor))
    }

    func enqueue(_ item: NotificationItem) {
        if self.blockingItemAndNode != nil {
            return
        }
        
        if let (_, topItemNode) = self.topItemAndNode {
            topItemNode.animateOut(completion: { [weak topItemNode] in
                topItemNode?.removeFromSupernode()
            })
        }
        
        let useCompactLayout = "".isEmpty
        
        let itemNode = item.node(compact: useCompactLayout)
        let island = item is SkygramPreviewNotification || (item is ChatMessageNotificationItem && SkygramDetail.islandAlerts.enabled)
        let containerNode = NotificationItemContainerNode(theme: self.presentationData.theme, contentNode: itemNode, island: island, reduceMotion: presentationData.reduceMotion)
        containerNode.item = item
        containerNode.dismissed = { [weak self, weak containerNode] _ in
            guard let self, let containerNode, self.topItemAndNode?.1 === containerNode else { return }
            self.timeoutTimer?.invalidate()
            self.timeoutTimer = nil
            containerNode.removeFromSupernode()
            self.topItemAndNode = nil
            self.displayingItemsUpdated?(false)
        }
        containerNode.cancelTimeout = { [weak self, weak containerNode] _ in
            guard let self, let containerNode, self.topItemAndNode?.1 === containerNode else { return }
            self.timeoutTimer?.invalidate()
            self.timeoutTimer = nil
        }
        containerNode.resumeTimeout = { [weak self, weak containerNode] _ in
            guard let self, let containerNode, self.topItemAndNode?.1 === containerNode else { return }
            self.resetTimeoutTimer()
        }
        self.topItemAndNode = (item, containerNode)
        
        if let blockingItemAndNode = self.blockingItemAndNode {
            self.insertSubnode(containerNode, belowSubnode: blockingItemAndNode.1)
        } else {
            self.addSubnode(containerNode)
        }
        
        if let validLayout = self.validLayout {
            containerNode.updateLayout(layout: validLayout, transition: .immediate)
            containerNode.frame = CGRect(origin: CGPoint(), size: validLayout.size)
            containerNode.animateIn()
        }
        
        self.displayingItemsUpdated?(true)
        
        self.resetTimeoutTimer()
    }
    
    func setBlocking(_ item: NotificationItem?) {
        if let (_, blockingItemNode) = self.blockingItemAndNode {
            blockingItemNode.animateOut(completion: { [weak blockingItemNode] in
                blockingItemNode?.removeFromSupernode()
            })
            self.blockingItemAndNode = nil
        }
        
        if let item = item {
            if let (_, topItemNode) = self.topItemAndNode {
                topItemNode.animateOut(completion: { [weak topItemNode] in
                    topItemNode?.removeFromSupernode()
                })
            }
            self.topItemAndNode = nil
            
            let useCompactLayout = "".isEmpty
            
            let itemNode = item.node(compact: useCompactLayout)
            let containerNode = NotificationItemContainerNode(theme: self.presentationData.theme, contentNode: itemNode)
            containerNode.item = item
            containerNode.dismissed = { [weak self] item in
                if let strongSelf = self {
                    if let (topItem, topItemNode) = strongSelf.topItemAndNode, topItem.groupingKey != nil && topItem.groupingKey == item.groupingKey {
                        topItemNode.removeFromSupernode()
                        strongSelf.topItemAndNode = nil
                        
                        if let strongSelf = self, strongSelf.topItemAndNode == nil {
                            strongSelf.displayingItemsUpdated?(false)
                        }
                    }
                }
            }
            containerNode.cancelTimeout = { [weak self] item in
                if let strongSelf = self {
                    if let (topItem, _) = strongSelf.topItemAndNode, topItem.groupingKey != nil && topItem.groupingKey == item.groupingKey {
                        strongSelf.timeoutTimer?.invalidate()
                        strongSelf.timeoutTimer = nil
                    }
                }
            }
            containerNode.resumeTimeout = { [weak self] item in
                if let strongSelf = self {
                    if let (topItem, _) = strongSelf.topItemAndNode, topItem.groupingKey != nil && topItem.groupingKey == item.groupingKey {
                        strongSelf.resetTimeoutTimer()
                    }
                }
            }
            self.blockingItemAndNode = (item, containerNode)
            self.addSubnode(containerNode)
            
            if let validLayout = self.validLayout {
                containerNode.updateLayout(layout: validLayout, transition: .immediate)
                containerNode.frame = CGRect(origin: CGPoint(), size: validLayout.size)
                containerNode.animateIn()
            }
            
            self.displayingItemsUpdated?(true)
        }
    }
    
    func removeItems(_ f: (NotificationItem) -> Bool) {
        if let (topItem, topItemNode) = self.topItemAndNode {
            if f(topItem) {
                self.topItemAndNode = nil
                topItemNode.animateOut(completion: { [weak self, weak topItemNode] in
                    topItemNode?.removeFromSupernode()
                    
                    if let strongSelf = self, strongSelf.topItemAndNode == nil {
                        strongSelf.displayingItemsUpdated?(false)
                    }
                })
            }
        }
    }
    
    private func resetTimeoutTimer() {
        self.timeoutTimer?.invalidate()
        let timeout: Double
        #if DEBUG
            timeout = 6.0
        #else
            timeout = 5.0
        #endif
        guard let (_, expected) = topItemAndNode else { return }
        let delay = UIAccessibility.isVoiceOverRunning ? max(8, timeout) : (expected.island ? 3.5 : timeout)
        let timeoutTimer = SwiftSignalKit.Timer(timeout: delay, repeat: false, completion: { [weak self, weak expected] in
            if let strongSelf = self {
                if let (_, topItemNode) = strongSelf.topItemAndNode, topItemNode === expected {
                    strongSelf.topItemAndNode = nil
                    strongSelf.displayingItemsUpdated?(false)
                    topItemNode.animateOut(completion: { [weak topItemNode] in
                        topItemNode?.removeFromSupernode()
                    })
                }
            }
        }, queue: Queue.mainQueue())
        self.timeoutTimer = timeoutTimer
        timeoutTimer.start()
    }
}
